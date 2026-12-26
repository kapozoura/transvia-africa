-- Lot 17 — Covoiturage complet : véhicule vérifié, options, point de rencontre, étapes, trajets réguliers,
-- groupes privés et « entre femmes », messagerie protégée, code et QR de prise en charge, tableau de bord.
-- Hypothèses à valider : véhicule approuvé obligatoire pour publier ; prix d'une étape proportionnel à la distance (500 FCFA minimum) ;
-- détour total de 30 % au plus ; répétition sur 4 semaines au plus ; passager sans code de prise en charge : conducteur payé 24 h après le départ ;
-- besoin particulier non prévu par le trajet (PMR, siège enfant, gros bagage, animal) : le conducteur doit accepter ;
-- numéros et liens bloqués dans les messages tant que la réservation n'est pas confirmée.

-- ========================= STRUCTURE =========================
create table public.carpool_vehicles (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  plate text not null,
  model text not null,                                  -- marque et modèle
  color text not null,
  year int not null check (year between 1980 and 2100),
  seats int not null check (seats between 1 and 8),     -- places passagers
  approved boolean not null default false,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index carpool_vehicles_plate_idx on public.carpool_vehicles (plate) where active;
create index carpool_vehicles_owner_idx on public.carpool_vehicles (owner_id);
create table public.carpool_circles (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  name text not null,
  kind text not null check (kind in ('campus', 'entreprise', 'evenement', 'quotidien', 'prive')),
  code text not null unique,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table public.carpool_members (
  circle_id uuid not null references public.carpool_circles(id),
  profile_id uuid not null references public.profiles(id),
  joined_at timestamptz not null default now(),
  primary key (circle_id, profile_id)
);
create index carpool_members_profile_idx on public.carpool_members (profile_id);
create table public.carpool_women (                     -- accès « entre femmes » : seule la décision est gardée
  profile_id uuid primary key references public.profiles(id),
  status text not null default 'en_attente' check (status in ('en_attente', 'valide', 'refuse')),
  requested_at timestamptz not null default now(),
  decided_at timestamptz
);
alter table public.carpool_trips
  add column vehicle_id uuid references public.carpool_vehicles(id), add column series_id uuid, add column stops text[] not null default '{}',
  add column meeting_point text, add column luggage text not null default 'moyen' check (luggage in ('petit', 'moyen', 'grand')),
  add column options text[] not null default '{}', add column women_only boolean not null default false, add column circle_id uuid references public.carpool_circles(id), add column note text;
create index carpool_trips_series_idx on public.carpool_trips (series_id) where series_id is not null;
create index carpool_trips_driver_idx on public.carpool_trips (driver_id, departs_at);
alter table public.carpool_bookings
  add column from_city text, add column to_city text, add column luggage text not null default 'petit' check (luggage in ('petit', 'moyen', 'grand')), add column needs text[] not null default '{}',
  add column code text not null default lpad((floor(random() * 1000000))::int::text, 6, '0'), add column boarded_at timestamptz;
create table public.carpool_messages (
  id bigint generated always as identity primary key,
  trip_id uuid not null references public.carpool_trips(id),
  passenger_id uuid not null references public.profiles(id),
  from_driver boolean not null,
  body text not null check (length(body) between 1 and 500),
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index carpool_messages_idx on public.carpool_messages (trip_id, passenger_id, id);
create index carpool_messages_passenger_idx on public.carpool_messages (passenger_id);
alter table public.carpool_vehicles enable row level security;
alter table public.carpool_circles enable row level security;
alter table public.carpool_members enable row level security;
alter table public.carpool_women enable row level security;
alter table public.carpool_messages enable row level security;
revoke all on public.carpool_vehicles, public.carpool_circles, public.carpool_members, public.carpool_women, public.carpool_messages from anon, authenticated;
grant select on public.carpool_vehicles, public.carpool_women to authenticated;
create policy carpool_vehicles_select on public.carpool_vehicles for select to authenticated using (owner_id = auth.uid() or public.is_staff());
create policy carpool_women_select on public.carpool_women for select to authenticated using (profile_id = auth.uid() or public.is_moderator());
-- Le code de prise en charge ne se lit que par carpool_my_code().
revoke select on public.carpool_bookings from anon, authenticated;
grant select (id, trip_id, passenger_id, seats, amount_fcfa, status, refunded_fcfa, driver_net_fcfa, commission_fcfa, created_at, decided_at, from_city, to_city, luggage, needs, boarded_at) on public.carpool_bookings to authenticated;

-- ========================= PAPIERS DU VÉHICULE (lots 9, 10, 12, 15) =========================
create or replace function public.doc_vehicle_owner(p_vehicle uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select owner_id from public.vtc_vehicles where id = p_vehicle
  union all select owner_id from public.fret_trucks where id = p_vehicle
  union all select owner_id from public.rental_vehicles where id = p_vehicle
  union all select owner_id from public.carpool_vehicles where id = p_vehicle
  union all select c.owner_id from public.bus_vehicles v join public.bus_companies c on c.id = v.company_id where v.id = p_vehicle
  limit 1
$$;
do $$
declare p record; v_def text;
begin
  for p in select * from (values
    ('public.doc_is_approved(uuid, doc_subject, text)', 'or exists (select 1 from public.fret_trucks where id::text = p_ref and approved)', 'or exists (select 1 from public.fret_trucks where id::text = p_ref and approved) or exists (select 1 from public.carpool_vehicles where id::text = p_ref and approved)'),
    ('public.doc_my_alerts()', '(select plate from public.fret_trucks where id::text = d.subject_ref)', '(select plate from public.fret_trucks where id::text = d.subject_ref), (select plate from public.carpool_vehicles where id::text = d.subject_ref)'),
    ('public.doc_activity_guard()', 'v_owner := new.driver_id; v_role := ''conducteur_covoiturage'';', 'v_owner := new.driver_id; v_vehicle := new.vehicle_id; v_role := ''conducteur_covoiturage'';'),
    ('public.notif_on_vehicle()', 'v_link := ''/fret/chauffeur'';', 'v_link := case tg_table_name when ''carpool_vehicles'' then ''/covoiturage/conducteur'' else ''/fret/chauffeur'' end;')) x(f, a, b) loop
    v_def := pg_get_functiondef(p.f::regprocedure);
    if strpos(v_def, p.a) = 0 then raise exception '% a changé : adapter le lot 17', p.f; end if;
    execute replace(v_def, p.a, p.b);
  end loop;
end $$;
create trigger doc_guard before update on public.carpool_vehicles for each row when (new.approved and not old.approved) execute function public.doc_guard();
create trigger notif_insert after insert on public.carpool_vehicles for each row execute function public.notif_on_vehicle();
create trigger notif_update after update on public.carpool_vehicles for each row when (new.approved is distinct from old.approved) execute function public.notif_on_vehicle();

create or replace function public.carpool_driver_check() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if not exists (select 1 from public.profile_roles where profile_id = auth.uid() and role = 'conducteur_covoiturage' and status = 'actif') then
    raise exception 'Rôle Conducteur Covoiturage non activé : demandez-le depuis Mon compte';
  end if;
end;
$$;
create or replace function public.carpool_vehicle_add(p_plate text, p_model text, p_color text, p_year int, p_seats int) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.carpool_driver_check();
  if length(trim(coalesce(p_plate, ''))) not between 3 and 20 or length(trim(coalesce(p_model, ''))) not between 2 and 60 or length(trim(coalesce(p_color, ''))) not between 2 and 30 then raise exception 'Indiquez la plaque, la marque et le modèle, et la couleur'; end if;
  if p_year is null or p_year not between 1980 and extract(year from now())::int + 1 then raise exception 'Année du véhicule invalide'; end if;
  if p_seats is null or p_seats not between 1 and 8 then raise exception 'Places passagers : 1 à 8'; end if;
  if (select count(*) from public.carpool_vehicles where owner_id = auth.uid() and active) >= 3 then raise exception 'Trois véhicules maximum : le covoiturage est entre particuliers'; end if;
  insert into public.carpool_vehicles (owner_id, plate, model, color, year, seats) values (auth.uid(), upper(trim(p_plate)), trim(p_model), trim(p_color), p_year, p_seats) returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Cette plaque est déjà enregistrée';
end;
$$;
create or replace function public.carpool_vehicle_remove(p_vehicle uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.carpool_trips where vehicle_id = p_vehicle and status = 'ouvert') then raise exception 'Ce véhicule a encore un trajet ouvert'; end if;
  update public.carpool_vehicles set active = false where id = p_vehicle and owner_id = auth.uid() and active;
  if not found then raise exception 'Véhicule introuvable'; end if;
end;
$$;
create or replace function public.carpool_vehicle_approve(p_vehicle uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  update public.carpool_vehicles set approved = coalesce(p_ok, false) where id = p_vehicle and active;
  if not found then raise exception 'Véhicule introuvable'; end if;
  perform public.log_admin('covoiturage ' || case when p_ok then 'véhicule approuvé' else 'approbation retirée' end, public.doc_vehicle_owner(p_vehicle), p_vehicle::text);
end;
$$;

-- ========================= ACCÈS : FEMMES ET GROUPES =========================
create or replace function public.carpool_women_request() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and id_verified and status = 'actif') then raise exception 'Faites d''abord vérifier votre identité depuis Mon compte'; end if;
  insert into public.carpool_women (profile_id) values (auth.uid());
  perform public.notif_team('femmes:' || auth.uid(), 'Accès « entre femmes » à vérifier', (select full_name from public.profiles where id = auth.uid()));
exception when unique_violation then raise exception 'Demande déjà envoyée';
end;
$$;
create or replace function public.carpool_women_decide(p_profile uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_profile = auth.uid() then raise exception 'Un autre membre de l''équipe doit décider pour vous'; end if;
  update public.carpool_women set status = case when p_ok then 'valide' else 'refuse' end, decided_at = now() where profile_id = p_profile and status = 'en_attente';
  if not found then raise exception 'Demande introuvable ou déjà traitée'; end if;
  perform public.notif_send(p_profile, 'femmes', case when p_ok then 'Accès « entre femmes » activé' else 'Accès « entre femmes » refusé' end, case when not p_ok then 'La pièce d''identité ne permet pas de l''accorder. Écrivez-nous depuis Aide si c''est une erreur' end, '/covoiturage');
  perform public.log_admin('accès entre femmes ' || case when p_ok then 'accordé' else 'refusé' end, p_profile, null);
end;
$$;
create or replace function public.carpool_new_code() returns text
language sql volatile set search_path = public as $$ select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + (get_byte(b, i) % 32), 1), '') from (select uuid_send(gen_random_uuid()) b) x, generate_series(0, 5) i $$;
create or replace function public.carpool_circle_create(p_name text, p_kind text) returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Connexion requise'; end if;
  if length(trim(coalesce(p_name, ''))) not between 3 and 60 then raise exception 'Nom du groupe : 3 à 60 caractères'; end if;
  if p_kind is null or p_kind not in ('campus', 'entreprise', 'evenement', 'quotidien', 'prive') then raise exception 'Choisissez un type de groupe'; end if;
  if (select count(*) from public.carpool_circles where owner_id = auth.uid() and active) >= 5 then raise exception 'Cinq groupes maximum'; end if;
  insert into public.carpool_circles (owner_id, name, kind, code) values (auth.uid(), trim(p_name), p_kind, public.carpool_new_code()) returning id into v_id;
  insert into public.carpool_members (circle_id, profile_id) values (v_id, auth.uid());
end;
$$;
create or replace function public.carpool_circle_join(p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare c public.carpool_circles;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Connexion requise'; end if;
  select * into c from public.carpool_circles where code = upper(regexp_replace(coalesce(p_code, ''), '[^A-Za-z0-9]', '', 'g')) and active;
  if not found then raise exception 'Code de groupe inconnu'; end if;
  insert into public.carpool_members (circle_id, profile_id) values (c.id, auth.uid()) on conflict do nothing;
  return c.name;
end;
$$;
-- Quitter un groupe, ou en retirer quelqu'un (créateur) : le code change alors, l'ancien ne sert plus.
create or replace function public.carpool_circle_leave(p_circle uuid, p_profile uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.carpool_circles; v_who uuid := coalesce(p_profile, auth.uid());
begin
  select * into c from public.carpool_circles where id = p_circle for update;
  if c.id is null or auth.uid() is null or (v_who <> auth.uid() and c.owner_id <> auth.uid()) then raise exception 'Groupe introuvable'; end if;
  if v_who = c.owner_id then raise exception 'Le créateur ne quitte pas son groupe : fermez-le'; end if;
  delete from public.carpool_members where circle_id = p_circle and profile_id = v_who;
  if not found then raise exception 'Personne introuvable dans ce groupe'; end if;
  if v_who <> auth.uid() then update public.carpool_circles set code = public.carpool_new_code() where id = p_circle; end if;
end;
$$;
create or replace function public.carpool_circle_close(p_circle uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.carpool_trips where circle_id = p_circle and status = 'ouvert') then raise exception 'Des trajets de ce groupe sont encore ouverts'; end if;
  update public.carpool_circles set active = false where id = p_circle and owner_id = auth.uid() and active;
  if not found then raise exception 'Groupe introuvable'; end if;
end;
$$;
create or replace function public.carpool_my_circles() returns table (id uuid, name text, kind text, code text, mine boolean, members int, people jsonb)
language sql stable security definer set search_path = public as $$
  select c.id, c.name, c.kind, case when c.owner_id = auth.uid() then c.code end, c.owner_id = auth.uid(), (select count(*)::int from public.carpool_members x where x.circle_id = c.id),
         case when c.owner_id = auth.uid() then (select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name) order by p.full_name) from public.carpool_members x join public.profiles p on p.id = x.profile_id where x.circle_id = c.id and p.id <> c.owner_id) end
  from public.carpool_circles c join public.carpool_members m on m.circle_id = c.id and m.profile_id = auth.uid() where c.active order by c.name
$$;

-- ========================= TRAJET : ÉTAPES, PLACES, VISIBILITÉ =========================
create or replace function public.carpool_path_km(p_path text[], p_from int, p_to int) returns int
language sql stable security definer set search_path = public as $$ select coalesce(sum(public.carpool_distance(p_path[i], p_path[i + 1])), 0)::int from generate_series(p_from, p_to - 1) i $$;
-- Prix d'une partie du trajet : proportionnel à la distance.
create or replace function public.carpool_part_price(p_price int, p_path text[], p_from int, p_to int) returns int
language sql stable security definer set search_path = public as $$
  select case when p_from = 1 and p_to = cardinality(p_path) then p_price
              else least(p_price, greatest(500, (round(p_price::numeric * public.carpool_path_km(p_path, p_from, p_to) / public.carpool_path_km(p_path, 1, cardinality(p_path)) / 100) * 100)::int)) end
$$;
create or replace function public.carpool_path(t public.carpool_trips) returns text[]
language sql immutable set search_path = public as $$ select array[t.origin] || t.stops || array[t.destination] $$;
-- Places libres entre deux villes du trajet : une place libérée à une étape peut être revendue.
create or replace function public.carpool_seats_between(p_trip uuid, p_from int, p_to int) returns int
language sql stable security definer set search_path = public as $$
  select t.seats_total - coalesce((select max(s.used) from generate_series(p_from, p_to - 1) i cross join lateral (
      select coalesce(sum(b.seats), 0)::int used from public.carpool_bookings b where b.trip_id = t.id and b.status in ('en_attente', 'confirmee', 'terminee')
        and coalesce(array_position(public.carpool_path(t), b.from_city), 1) <= i and coalesce(array_position(public.carpool_path(t), b.to_city), cardinality(public.carpool_path(t))) > i) s), 0)
  from public.carpool_trips t where t.id = p_trip
$$;
create or replace function public.carpool_seats_left(p_trip uuid) returns int
language sql stable security definer set search_path = public as $$ select public.carpool_seats_between(id, 1, cardinality(stops) + 2) from public.carpool_trips where id = p_trip $$;
create or replace function public.carpool_can_see(p_trip uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (select 1 from public.carpool_trips t where t.id = p_trip and (t.driver_id = auth.uid() or public.is_staff()
    or exists (select 1 from public.carpool_bookings b where b.trip_id = t.id and b.passenger_id = auth.uid())
    or ((not t.women_only or exists (select 1 from public.carpool_women w where w.profile_id = auth.uid() and w.status = 'valide'))
        and (t.circle_id is null or exists (select 1 from public.carpool_members m where m.circle_id = t.circle_id and m.profile_id = auth.uid())))))
$$;
create or replace function public.carpool_has_booking(p_trip uuid) returns boolean
language sql stable security definer set search_path = public as $$ select exists (select 1 from public.carpool_bookings where trip_id = p_trip and passenger_id = auth.uid()) $$;
-- Une ligne se lit directement par le conducteur, ses passagers et l'équipe ; le reste passe par la recherche.
drop policy carpool_trips_select on public.carpool_trips;
create policy carpool_trips_select on public.carpool_trips for select to authenticated using (driver_id = auth.uid() or public.is_staff() or public.carpool_has_booking(id));

-- ========================= CONDUCTEUR =========================
drop function public.carpool_publish(text, text, timestamptz, int, int, boolean);
-- p_days (1 = lundi … 7 = dimanche) et p_weeks : trajet régulier, une date par trajet réel. Renvoie le nombre de trajets publiés.
create function public.carpool_publish(p_origin text, p_destination text, p_departs_at timestamptz, p_seats int, p_price int, p_instant boolean, p_vehicle uuid, p_meeting text,
  p_stops text[] default '{}', p_luggage text default 'moyen', p_options text[] default '{}', p_women boolean default false, p_circle uuid default null, p_note text default null, p_days int[] default null, p_weeks int default 1) returns int
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_suggested int; v_cap int; v public.carpool_vehicles; v_path text[] := array[p_origin] || coalesce(p_stops, '{}') || array[p_destination]; v_km int; v_dates timestamptz[]; v_at timestamptz; v_series uuid; i int;
begin
  perform public.carpool_driver_check();
  perform pg_advisory_xact_lock(hashtext('covoit' || v_uid::text));
  v_suggested := public.carpool_suggested_price(p_origin, p_destination);
  if v_suggested is null then raise exception 'Trajet non disponible'; end if;
  if cardinality(v_path) > 5 or cardinality(v_path) <> (select count(distinct c) from unnest(v_path) c) then raise exception 'Étapes invalides : trois villes différentes au plus'; end if;
  for i in 1 .. cardinality(v_path) - 1 loop if public.carpool_distance(v_path[i], v_path[i + 1]) is null then raise exception 'Étape inconnue'; end if; end loop;
  v_km := public.carpool_path_km(v_path, 1, cardinality(v_path));
  if v_km > public.carpool_distance(p_origin, p_destination) * 1.3 then raise exception 'Ces étapes font un trop grand détour (30 %% au plus)'; end if;
  select * into v from public.carpool_vehicles where id = p_vehicle and owner_id = v_uid and active;
  if not found or not v.approved then raise exception 'Choisissez un véhicule approuvé par Transvia'; end if;
  if p_seats is null or p_seats < 1 or p_seats > v.seats then raise exception 'Nombre de places invalide (1 à % pour ce véhicule)', v.seats; end if;
  v_cap := round(v_suggested * 1.4);
  if p_price is null or p_price < 500 then raise exception 'Prix minimum : 500 FCFA'; end if;
  if p_price > v_cap then raise exception 'Prix trop élevé : le covoiturage est un partage de frais (maximum % FCFA par place)', v_cap; end if;
  if length(trim(coalesce(p_meeting, ''))) not between 5 and 200 then raise exception 'Indiquez le point de rencontre (lieu connu et facile à trouver)'; end if;
  if p_luggage is null or p_luggage not in ('petit', 'moyen', 'grand') then raise exception 'Choisissez la taille des bagages'; end if;
  if not coalesce(p_options, '{}') <@ array['climatisation', 'musique', 'discussion', 'recharge', 'animaux', 'non_fumeur', 'pmr', 'siege_enfant'] then raise exception 'Option inconnue'; end if;
  if p_women and not exists (select 1 from public.carpool_women where profile_id = v_uid and status = 'valide') then raise exception 'Trajet entre femmes : demandez d''abord cet accès'; end if;
  if p_circle is not null and not exists (select 1 from public.carpool_members m join public.carpool_circles c on c.id = m.circle_id and c.active where m.circle_id = p_circle and m.profile_id = v_uid) then raise exception 'Vous ne faites pas partie de ce groupe'; end if;
  if p_departs_at is null then raise exception 'Indiquez la date et l''heure de départ'; end if;
  if coalesce(cardinality(p_days), 0) > 0 then
    if not p_days <@ array[1, 2, 3, 4, 5, 6, 7] or p_weeks is null or p_weeks not between 1 and 4 then raise exception 'Répétition invalide : 1 à 4 semaines'; end if;
    select array_agg(p_departs_at + make_interval(days => d) order by d) into v_dates from generate_series(0, p_weeks * 7 - 1) d where extract(isodow from (p_departs_at + make_interval(days => d)) at time zone 'Africa/Abidjan')::int = any (p_days);
    if cardinality(v_dates) > 1 then v_series := gen_random_uuid(); end if;
  else v_dates := array[p_departs_at];
  end if;
  foreach v_at in array v_dates loop
    if v_at < now() + interval '30 minutes' then raise exception 'Le départ doit être dans plus de 30 minutes'; end if;
    if v_at > now() + interval '60 days' then raise exception 'Publiez au plus 60 jours à l''avance'; end if;
    if exists (select 1 from public.carpool_trips t where t.driver_id = v_uid and t.status = 'ouvert' and t.departs_at < v_at + make_interval(mins => v_km) and t.departs_at + make_interval(mins => public.carpool_path_km(public.carpool_path(t), 1, cardinality(t.stops) + 2)) > v_at) then
      raise exception 'Vous avez déjà un trajet sur ce créneau : %', public.notif_at(v_at);
    end if;
    insert into public.carpool_trips (driver_id, origin, destination, departs_at, seats_total, price_fcfa, instant_booking, vehicle_id, series_id, stops, meeting_point, luggage, options, women_only, circle_id, note)
    values (v_uid, p_origin, p_destination, v_at, p_seats, p_price, coalesce(p_instant, true), p_vehicle, v_series, coalesce(p_stops, '{}'), trim(p_meeting), p_luggage, coalesce(p_options, '{}'), coalesce(p_women, false), p_circle, nullif(left(trim(coalesce(p_note, '')), 300), ''));
  end loop;
  return cardinality(v_dates);
end;
$$;
create or replace function public.carpool_update_trip(p_trip uuid, p_seats int, p_meeting text, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.carpool_trips; v_used int; r record;
begin
  select * into t from public.carpool_trips where id = p_trip and driver_id = auth.uid() for update;
  if not found or t.status <> 'ouvert' or t.departs_at <= now() then raise exception 'Ce trajet ne peut plus être modifié'; end if;
  v_used := t.seats_total - public.carpool_seats_left(p_trip);
  if p_seats is null or p_seats < greatest(v_used, 1) or p_seats > coalesce((select seats from public.carpool_vehicles where id = t.vehicle_id), 8) then raise exception 'Places : au moins % (déjà réservées), sans dépasser celles du véhicule', greatest(v_used, 1); end if;
  if length(trim(coalesce(p_meeting, ''))) not between 5 and 200 then raise exception 'Indiquez le point de rencontre (lieu connu et facile à trouver)'; end if;
  update public.carpool_trips set seats_total = p_seats, meeting_point = trim(p_meeting), note = nullif(left(trim(coalesce(p_note, '')), 300), '') where id = p_trip;
  if trim(p_meeting) is distinct from t.meeting_point then
    for r in select id, passenger_id from public.carpool_bookings where trip_id = p_trip and status in ('en_attente', 'confirmee') loop
      perform public.notif_send(r.passenger_id, 'covoiturage:' || r.id, 'Nouveau point de rencontre', trim(p_meeting) || ' (' || t.origin || ' → ' || t.destination || ', ' || public.notif_at(t.departs_at) || ')', '/covoiturage/reservations');
    end loop;
  end if;
end;
$$;
create or replace function public.carpool_cancel_series(p_series uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in select id from public.carpool_trips where series_id = p_series and driver_id = auth.uid() and status = 'ouvert' and departs_at > now() loop perform public.carpool_cancel_trip(r.id); n := n + 1; end loop;
  if n = 0 then raise exception 'Aucun trajet à venir dans cette série'; end if;
  return n;
end;
$$;

-- Prise en charge : code du passager, ouvert 2 h avant le départ.
create or replace function public.carpool_board(p_booking uuid, p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare b public.carpool_bookings; t public.carpool_trips;
begin
  select * into b from public.carpool_bookings where id = p_booking for update;
  select * into t from public.carpool_trips where id = b.trip_id;
  if b.id is null or t.driver_id is distinct from auth.uid() then raise exception 'Réservation introuvable pour vos trajets'; end if;
  if b.status <> 'confirmee' or t.status <> 'ouvert' then raise exception 'Cette réservation n''est pas valable'; end if;
  if b.boarded_at is not null then raise exception 'Passager déjà à bord'; end if;
  if t.departs_at > now() + interval '2 hours' then raise exception 'La prise en charge ouvre 2 h avant le départ'; end if;
  if b.code <> trim(coalesce(p_code, '')) then raise exception 'Code incorrect'; end if;
  update public.carpool_bookings set boarded_at = now() where id = p_booking;
  return (select split_part(full_name, ' ', 1) from public.profiles where id = b.passenger_id) || ', ' || b.seats || ' place(s)';
end;
$$;
create or replace function public.carpool_pay(p_booking uuid) returns int
language plpgsql security definer set search_path = public as $$
declare b public.carpool_bookings; t public.carpool_trips; v_comm int; v_net int;
begin
  select * into b from public.carpool_bookings where id = p_booking for update; select * into t from public.carpool_trips where id = b.trip_id;
  v_comm := round(b.amount_fcfa * 0.08); v_net := b.amount_fcfa - v_comm;
  perform public.wallet_post(t.driver_id, v_net, 'revenu', 'Covoiturage ' || coalesce(b.from_city, t.origin) || ' → ' || coalesce(b.to_city, t.destination), auth.uid());
  update public.carpool_bookings set status = 'terminee', driver_net_fcfa = v_net, commission_fcfa = v_comm, decided_at = now() where id = p_booking;
  return v_net;
end;
$$;
-- Passager à bord (code vérifié) : payé tout de suite. Sinon l'argent attend 24 h après le départ, le temps d'un signalement.
create or replace function public.carpool_complete_trip(p_trip uuid) returns int
language plpgsql security definer set search_path = public as $$
declare t public.carpool_trips; r record; v_total int := 0;
begin
  select * into t from public.carpool_trips where id = p_trip for update;
  if not found or t.driver_id is distinct from auth.uid() then raise exception 'Trajet introuvable'; end if;
  if t.status <> 'ouvert' then raise exception 'Trajet déjà clôturé'; end if;
  if t.departs_at > now() then raise exception 'Le trajet ne peut être terminé qu''après l''heure de départ'; end if;
  for r in select b.id, b.passenger_id, b.amount_fcfa, b.status, b.boarded_at from public.carpool_bookings b where b.trip_id = p_trip and b.status in ('en_attente', 'confirmee')
             and not exists (select 1 from public.sec_incidents i where i.object_id = b.id and i.by_passenger and i.status = 'ouvert') for update loop
    if r.status = 'en_attente' then perform public.carpool_refund(r.id, r.amount_fcfa, 'refusee');   -- demande jamais acceptée : remboursée
    elsif r.boarded_at is not null or t.departs_at < now() - interval '24 hours' then v_total := v_total + public.carpool_pay(r.id);
    else perform public.notif_send(r.passenger_id, 'covoiturage:' || r.id, 'Avez-vous fait ce trajet ?', t.origin || ' → ' || t.destination || ' : votre code n''a pas été vérifié. En cas de problème, signalez-le dans les 24 h ; sinon le conducteur est payé', '/covoiturage/reservations');
    end if;
  end loop;
  update public.carpool_trips set status = 'termine' where id = p_trip;
  return v_total;
end;
$$;
-- Paiements en attente depuis plus de 24 h, sans signalement ouvert : lancé quand le conducteur ou le passager ouvre ses pages.
create or replace function public.carpool_release() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  for r in select b.id from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id where b.status = 'confirmee' and t.status = 'termine' and t.departs_at < now() - interval '24 hours' and auth.uid() in (t.driver_id, b.passenger_id)
             and not exists (select 1 from public.sec_incidents i where i.object_id = b.id and i.by_passenger and i.status = 'ouvert') for update of b skip locked loop
    perform public.carpool_pay(r.id); n := n + 1;
  end loop;
  return n;
end;
$$;
drop function public.carpool_trip_passengers(uuid);
create function public.carpool_trip_passengers(p_trip uuid)
returns table (booking_id uuid, passenger_id uuid, passenger_name text, phone text, seats int, status carpool_booking_status, from_city text, to_city text, luggage text, needs text[], boarded_at timestamptz, verified boolean, unread int)
language sql stable security definer set search_path = public as $$
  select b.id, b.passenger_id, p.full_name, case when b.status in ('confirmee', 'terminee') then p.phone end, b.seats, b.status, coalesce(b.from_city, t.origin), coalesce(b.to_city, t.destination), b.luggage, b.needs, b.boarded_at, p.id_verified,
         (select count(*)::int from public.carpool_messages m where m.trip_id = t.id and m.passenger_id = b.passenger_id and not m.from_driver and m.read_at is null)
  from public.carpool_bookings b join public.profiles p on p.id = b.passenger_id join public.carpool_trips t on t.id = b.trip_id
  where b.trip_id = p_trip and (t.driver_id = auth.uid() or public.is_staff()) order by b.created_at
$$;
create or replace function public.carpool_driver_stats() returns table (trips int, seats_offered int, seats_sold int, net_fcfa bigint, pending_fcfa bigint, stars numeric, ratings int)
language sql stable security definer set search_path = public as $$
  select (select count(*)::int from public.carpool_trips where driver_id = auth.uid() and status = 'termine' and departs_at > now() - interval '30 days'),
    (select coalesce(sum(seats_total), 0)::int from public.carpool_trips where driver_id = auth.uid() and status = 'termine' and departs_at > now() - interval '30 days'),
    (select coalesce(sum(t.seats_total - public.carpool_seats_left(t.id)), 0)::int from public.carpool_trips t where t.driver_id = auth.uid() and t.status = 'termine' and t.departs_at > now() - interval '30 days'),
    (select coalesce(sum(b.driver_net_fcfa), 0) from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id where t.driver_id = auth.uid() and b.decided_at > now() - interval '30 days'),
    (select coalesce(sum(b.amount_fcfa), 0) from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id where t.driver_id = auth.uid() and b.status = 'confirmee'),
    (select round(avg(r.stars), 1) from public.sec_ratings r where r.target_id = auth.uid() and r.as_driver), (select count(*)::int from public.sec_ratings r where r.target_id = auth.uid() and r.as_driver)
$$;

-- ========================= PASSAGER =========================
drop function public.carpool_search(text, text, date);
create function public.carpool_search(p_origin text default null, p_destination text default null, p_day date default null, p_seats int default 1, p_time time default null, p_options text[] default '{}', p_scope text default 'tous', p_trip uuid default null)
returns table (id uuid, origin text, destination text, trip_origin text, trip_destination text, stops text[], departs_at timestamptz, km int, price_fcfa int, instant_booking boolean, seats_left int, driver_name text, driver_verified boolean, driver_trips int, driver_since date,
               vehicle text, vehicle_year int, luggage text, options text[], women_only boolean, circle text, circle_kind text, meeting_point text, note text, series_id uuid, series_left int, mine boolean, booked boolean)
language sql stable security definer set search_path = public as $$
  select t.id, x.path[x.a], x.path[x.b], t.origin, t.destination, t.stops, t.departs_at + make_interval(mins => public.carpool_path_km(x.path, 1, x.a)), public.carpool_path_km(x.path, x.a, x.b), public.carpool_part_price(t.price_fcfa, x.path, x.a, x.b), t.instant_booking,
         s.n, split_part(p.full_name, ' ', 1), p.id_verified, (select count(*)::int from public.carpool_trips d where d.driver_id = t.driver_id and d.status = 'termine'), p.created_at::date,
         v.model || ' ' || lower(v.color), v.year, t.luggage, t.options, t.women_only, c.name, c.kind, case when x.a = 1 then t.meeting_point else 'À convenir avec le conducteur à ' || x.path[x.a] end, t.note, t.series_id,
         case when t.series_id is not null then (select count(*)::int from public.carpool_trips o where o.series_id = t.series_id and o.status = 'ouvert' and o.departs_at > now()) end,
         t.driver_id = auth.uid(), exists (select 1 from public.carpool_bookings b where b.trip_id = t.id and b.passenger_id = auth.uid() and b.status in ('en_attente', 'confirmee'))
  from public.carpool_trips t join public.profiles p on p.id = t.driver_id and p.status = 'actif'
  join public.profile_roles r on r.profile_id = t.driver_id and r.role = 'conducteur_covoiturage' and r.status = 'actif'
  left join public.carpool_vehicles v on v.id = t.vehicle_id left join public.carpool_circles c on c.id = t.circle_id
  cross join lateral (select public.carpool_path(t) as path, coalesce(array_position(public.carpool_path(t), p_origin), case when p_origin is null then 1 end) as a, coalesce(array_position(public.carpool_path(t), p_destination), case when p_destination is null then cardinality(t.stops) + 2 end) as b) x
  cross join lateral (select public.carpool_seats_between(t.id, x.a, x.b) n) s
  where t.status = 'ouvert' and t.departs_at > now() and x.a < x.b and (p_trip is null or t.id = p_trip) and public.carpool_can_see(t.id)
    and (p_day is null or (t.departs_at at time zone 'Africa/Abidjan')::date = p_day) and (p_trip is not null or s.n >= greatest(coalesce(p_seats, 1), 1)) and coalesce(p_options, '{}') <@ t.options
    and case coalesce(p_scope, 'tous') when 'femmes' then t.women_only when 'groupes' then t.circle_id is not null else true end
  order by case when p_time is not null then abs(extract(epoch from (t.departs_at at time zone 'Africa/Abidjan')::time - p_time)) end nulls last, t.departs_at limit 50
$$;

drop function public.carpool_book(uuid, int);
-- p_series : réserve aussi toutes les dates suivantes de la série où il reste assez de places. Renvoie le nombre de réservations.
create function public.carpool_book(p_trip uuid, p_seats int, p_from text default null, p_to text default null, p_luggage text default 'petit', p_needs text[] default '{}', p_series boolean default false) returns int
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); t public.carpool_trips; r record; v_path text[]; a int; b int; v_amount int; v_total int := 0; v_balance bigint; v_ask boolean; n int := 0;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if p_seats is null or p_seats < 1 then raise exception 'Nombre de places invalide'; end if;
  if p_luggage is null or p_luggage not in ('petit', 'moyen', 'grand') then raise exception 'Choisissez la taille de votre bagage'; end if;
  if not coalesce(p_needs, '{}') <@ array['pmr', 'siege_enfant', 'animaux'] then raise exception 'Besoin inconnu'; end if;
  select * into t from public.carpool_trips where id = p_trip;
  if not found or not public.carpool_can_see(p_trip) then raise exception 'Trajet indisponible'; end if;
  if p_series and t.series_id is null then raise exception 'Ce trajet n''est pas régulier'; end if;
  for r in select id from public.carpool_trips where id = p_trip or (p_series and series_id = t.series_id and departs_at > t.departs_at and status = 'ouvert') order by departs_at loop
    select * into t from public.carpool_trips where id = r.id for update;     -- verrou : pas de sur-réservation
    v_path := public.carpool_path(t); a := coalesce(array_position(v_path, p_from), 1); b := coalesce(array_position(v_path, p_to), cardinality(v_path));
    if r.id = p_trip then
      if t.status <> 'ouvert' then raise exception 'Trajet indisponible'; end if;
      if t.driver_id = v_uid then raise exception 'Vous ne pouvez pas réserver votre propre trajet'; end if;
      if t.departs_at <= now() then raise exception 'Ce trajet est déjà parti'; end if;
      if a >= b or (p_from is not null and v_path[a] <> p_from) or (p_to is not null and v_path[b] <> p_to) then raise exception 'Ce trajet ne passe pas par ces villes dans ce sens'; end if;
      if p_seats > public.carpool_seats_between(t.id, a, b) then raise exception 'Pas assez de places disponibles'; end if;
      if exists (select 1 from public.carpool_bookings where trip_id = t.id and passenger_id = v_uid and status in ('en_attente', 'confirmee')) then raise exception 'Vous avez déjà réservé ce trajet'; end if;
    elsif p_seats > public.carpool_seats_between(t.id, a, b) or exists (select 1 from public.carpool_bookings where trip_id = t.id and passenger_id = v_uid and status in ('en_attente', 'confirmee')) then continue;
    end if;
    v_amount := public.carpool_part_price(t.price_fcfa, v_path, a, b) * p_seats; v_total := v_total + v_amount;
    select balance_fcfa into v_balance from public.wallets where profile_id = v_uid;
    if v_balance is null or v_balance < v_amount then raise exception 'Solde Wallet insuffisant : il faut au moins % FCFA', v_total; end if;
    -- un besoin que le trajet ne prévoit pas : le conducteur décide
    v_ask := not t.instant_booking or not coalesce(p_needs, '{}') <@ t.options or array_position(array['petit', 'moyen', 'grand'], p_luggage) > array_position(array['petit', 'moyen', 'grand'], t.luggage);
    perform public.wallet_post(v_uid, -v_amount, 'paiement', 'Covoiturage ' || v_path[a] || ' → ' || v_path[b] || ' (' || p_seats || ' place(s))', v_uid);
    insert into public.carpool_bookings (trip_id, passenger_id, seats, amount_fcfa, status, from_city, to_city, luggage, needs)
    values (t.id, v_uid, p_seats, v_amount, case when v_ask then 'en_attente' else 'confirmee' end::carpool_booking_status, v_path[a], v_path[b], p_luggage, coalesce(p_needs, '{}'));
    n := n + 1;
  end loop;
  return n;
end;
$$;
create or replace function public.carpool_my_bookings()
returns table (id uuid, trip_id uuid, from_city text, to_city text, departs_at timestamptz, trip_departs_at timestamptz, seats int, amount_fcfa int, refunded_fcfa int, status carpool_booking_status, trip_status carpool_trip_status, boarded_at timestamptz, code text, driver_name text, driver_phone text,
               vehicle text, plate text, meeting_point text, note text, series_id uuid, refund_now int, unread int)
language sql stable security definer set search_path = public as $$
  select b.id, t.id, coalesce(b.from_city, t.origin), coalesce(b.to_city, t.destination), t.departs_at + make_interval(mins => public.carpool_path_km(public.carpool_path(t), 1, coalesce(array_position(public.carpool_path(t), b.from_city), 1))), t.departs_at, b.seats, b.amount_fcfa, b.refunded_fcfa, b.status, t.status, b.boarded_at,
         case when b.status = 'confirmee' and b.boarded_at is null then b.code end, split_part(p.full_name, ' ', 1), case when b.status = 'confirmee' then p.phone end,
         v.model || ' ' || lower(v.color), case when b.status in ('confirmee', 'terminee') then v.plate end, case when b.from_city is null or b.from_city = t.origin then t.meeting_point else 'À convenir avec le conducteur à ' || b.from_city end, t.note, t.series_id,
         case when b.status in ('en_attente', 'confirmee') and t.departs_at > now() then case when b.status = 'en_attente' or t.departs_at >= now() + interval '24 hours' then b.amount_fcfa when t.departs_at >= now() + interval '6 hours' then round(b.amount_fcfa * 0.5)::int else 0 end end,
         (select count(*)::int from public.carpool_messages m where m.trip_id = t.id and m.passenger_id = b.passenger_id and m.from_driver and m.read_at is null)
  from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id join public.profiles p on p.id = t.driver_id left join public.carpool_vehicles v on v.id = t.vehicle_id
  where b.passenger_id = auth.uid() order by (b.status in ('en_attente', 'confirmee')) desc, case when b.status in ('en_attente', 'confirmee') then t.departs_at end, t.departs_at desc limit 60
$$;

-- ========================= MESSAGERIE =========================
-- Coordonnées ou lien dans un message.
create or replace function public.carpool_has_contact(p_body text) returns boolean
language sql immutable set search_path = public as $$
  select p_body ~ '(\+?[0-9][ .()_-]{0,2}){8,}' or p_body ~* '[^ ]+@[^ ]+' or p_body ~* '(https?://|www\.|\.(com|ci|net|org|fr|me)\y)' or p_body ~* '(whats?.?app|watsap|telegram|messenger|signal\.)'
$$;
create or replace function public.carpool_send(p_trip uuid, p_passenger uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.carpool_trips; v_uid uuid := auth.uid(); v_driver boolean; v_pass uuid; v_body text := trim(coalesce(p_body, '')); v_ok boolean;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  select * into t from public.carpool_trips where id = p_trip;
  if not found or not public.carpool_can_see(p_trip) then raise exception 'Trajet introuvable'; end if;
  v_driver := t.driver_id = v_uid; v_pass := case when v_driver then p_passenger else v_uid end;
  if v_driver and not exists (select 1 from public.carpool_messages where trip_id = p_trip and passenger_id = v_pass) and not exists (select 1 from public.carpool_bookings where trip_id = p_trip and passenger_id = v_pass) then raise exception 'Cette personne ne vous a pas écrit'; end if;
  if t.status = 'annule' or t.departs_at < now() - interval '7 days' then raise exception 'Cette conversation est fermée'; end if;
  v_ok := exists (select 1 from public.carpool_bookings where trip_id = p_trip and passenger_id = v_pass and status in ('confirmee', 'terminee'));
  if not v_ok and t.departs_at <= now() then raise exception 'Ce trajet est déjà parti'; end if;
  if length(v_body) not between 1 and 500 then raise exception 'Message de 1 à 500 caractères'; end if;
  if not v_ok and public.carpool_has_contact(v_body) then raise exception 'Pas de numéro, d''adresse ni de lien avant une réservation confirmée : le téléphone s''affiche ensuite automatiquement'; end if;
  if (select count(*) from public.carpool_messages m join public.carpool_trips x on x.id = m.trip_id where m.created_at > now() - interval '1 hour' and ((m.from_driver and x.driver_id = v_uid) or (not m.from_driver and m.passenger_id = v_uid))) >= 40 then raise exception 'Trop de messages : réessayez dans une heure'; end if;
  insert into public.carpool_messages (trip_id, passenger_id, from_driver, body) values (p_trip, v_pass, v_driver, v_body);
  perform public.notif_send(case when v_driver then v_pass else t.driver_id end, 'message:' || p_trip || ':' || v_pass, 'Message de ' || coalesce((select nullif(split_part(full_name, ' ', 1), '') from public.profiles where id = v_uid), 'covoiturage'),
    left(v_body, 100), '/covoiturage/messages/' || p_trip || case when v_driver then '' else '?p=' || v_pass end);
end;
$$;
-- L'équipe ne lit une conversation que si un signalement existe sur la réservation.
create or replace function public.carpool_thread(p_trip uuid, p_passenger uuid default null) returns table (id bigint, from_driver boolean, body text, created_at timestamptz, read_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare v_driver uuid; v_pass uuid;
begin
  select driver_id into v_driver from public.carpool_trips where carpool_trips.id = p_trip;
  v_pass := case when auth.uid() = v_driver or (p_passenger is not null and public.is_moderator()) then p_passenger else auth.uid() end;
  if auth.uid() is null or v_driver is null or (auth.uid() not in (v_driver, v_pass) and not exists (select 1 from public.sec_incidents i join public.carpool_bookings b on b.id = i.object_id where b.trip_id = p_trip and b.passenger_id = v_pass)) then return; end if;
  if auth.uid() in (v_driver, v_pass) then update public.carpool_messages m set read_at = now() where m.trip_id = p_trip and m.passenger_id = v_pass and m.from_driver = (auth.uid() = v_pass) and m.read_at is null; end if;
  return query select m.id, m.from_driver, m.body, m.created_at, m.read_at from public.carpool_messages m where m.trip_id = p_trip and m.passenger_id = v_pass order by m.id desc limit 200;
end;
$$;
create or replace function public.carpool_threads() returns table (trip_id uuid, passenger_id uuid, as_driver boolean, other_name text, label text, departs_at timestamptz, last_body text, last_at timestamptz, unread int)
language sql stable security definer set search_path = public as $$
  select t.id, m.passenger_id, t.driver_id = auth.uid(), split_part(o.full_name, ' ', 1), t.origin || ' → ' || t.destination, t.departs_at, (array_agg(m.body order by m.id desc))[1], max(m.created_at), count(*) filter (where m.read_at is null and m.from_driver <> (t.driver_id = auth.uid()))::int
  from public.carpool_messages m join public.carpool_trips t on t.id = m.trip_id join public.profiles o on o.id = case when t.driver_id = auth.uid() then m.passenger_id else t.driver_id end
  where auth.uid() in (t.driver_id, m.passenger_id) group by t.id, m.passenger_id, o.full_name order by max(m.created_at) desc limit 50
$$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'carpool\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('carpool_distance', 'carpool_suggested_price', 'carpool_seats_left', 'carpool_seats_between', 'carpool_refund', 'carpool_driver_check', 'carpool_new_code', 'carpool_path_km', 'carpool_part_price', 'carpool_path', 'carpool_pay', 'carpool_has_contact') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;
