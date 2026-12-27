-- Lot 24 — code PIN avant de payer, appareils connectés, VTC qui se répète, quais et objets trouvés, entretien des camions, boîte à idées.
-- Hypothèses à valider : 5 codes faux bloquent 15 minutes ; un code vaut 2 minutes ; courses répétées payées 48 h avant ; objets déclarés dans les 30 jours.

-- ========================= CODE PIN =========================
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;
create table public.sec_pins (profile_id uuid primary key references public.profiles(id) on delete cascade, hash text not null, fails int not null default 0, locked_until timestamptz, updated_at timestamptz not null default now());
create table public.sec_pin_unlocks (profile_id uuid not null references public.profiles(id) on delete cascade, session_id uuid not null, until timestamptz not null, primary key (profile_id, session_id));
-- Connexion en cours, lue dans le jeton signé par Supabase.
create or replace function public.sec_session_id() returns uuid
language plpgsql stable set search_path = public as $$ begin return coalesce((nullif(current_setting('request.jwt.claims', true), '')::jsonb->>'session_id')::uuid, '00000000-0000-0000-0000-000000000000'); exception when others then return '00000000-0000-0000-0000-000000000000'; end; $$;
-- Connexion faite avec le mot de passe il y a moins de 10 minutes : permet de remplacer un code oublié.
create or replace function public.sec_fresh() returns boolean
language sql stable security definer set search_path = public as $$ select exists (select 1 from auth.sessions where id = public.sec_session_id() and user_id = auth.uid() and created_at > now() - interval '10 minutes') $$;
create or replace function public.sec_pin_ok(p_profile uuid) returns boolean
language sql stable security definer set search_path = public as $$ select public.sys_on() or not exists (select 1 from public.sec_pins where profile_id = p_profile) or exists (select 1 from public.sec_pin_unlocks where profile_id = p_profile and session_id = public.sec_session_id() and until > now()) $$;
create or replace function public.sec_pin_state() returns table (active boolean, locked_until timestamptz, unlocked boolean, fresh boolean)
language sql stable security definer set search_path = public as $$
  select p.profile_id is not null, case when p.locked_until > now() then p.locked_until end, p.profile_id is not null and public.sec_pin_ok(auth.uid()), public.sec_fresh() from (select 1) x left join public.sec_pins p on p.profile_id = auth.uid() where auth.uid() is not null
$$;
-- Ces fonctions répondent au lieu de lever une erreur : une erreur effacerait le compte des essais.
create or replace function public.sec_pin_check(p_pin text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare p public.sec_pins; v_fails int;
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'message', 'Connexion requise'); end if;
  select * into p from public.sec_pins where profile_id = auth.uid() for update;
  if not found then return jsonb_build_object('ok', true); end if;
  if p.locked_until > now() then return jsonb_build_object('ok', false, 'message', 'Trop de codes faux : réessayez dans ' || ceil(extract(epoch from p.locked_until - now()) / 60)::int || ' min'); end if;
  if extensions.crypt(coalesce(trim(p_pin), ''), p.hash) = p.hash then
    update public.sec_pins set fails = 0, locked_until = null where profile_id = p.profile_id;
    insert into public.sec_pin_unlocks values (p.profile_id, public.sec_session_id(), now() + interval '2 minutes') on conflict (profile_id, session_id) do update set until = excluded.until;
    return jsonb_build_object('ok', true);
  end if;
  v_fails := p.fails + 1;
  update public.sec_pins set fails = case when v_fails >= 5 then 0 else v_fails end, locked_until = case when v_fails >= 5 then now() + interval '15 minutes' end where profile_id = p.profile_id;
  if v_fails >= 5 then perform public.notif_send(p.profile_id, 'pin', 'Code PIN bloqué 15 minutes', 'Cinq codes faux de suite. Si ce n''est pas vous, changez votre mot de passe', '/compte/securite', true); end if;
  return jsonb_build_object('ok', false, 'message', case when v_fails >= 5 then 'Trop de codes faux : réessayez dans 15 min' else 'Code PIN faux : il reste ' || (5 - v_fails) || ' essai(s)' end);
end;
$$;
create or replace function public.sec_pin_set(p_new text, p_old text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb; v_new text := trim(coalesce(p_new, ''));
begin
  if auth.uid() is null then return jsonb_build_object('ok', false, 'message', 'Connexion requise'); end if;
  if v_new !~ '^[0-9]{4,6}$' then return jsonb_build_object('ok', false, 'message', 'Le code PIN a de 4 à 6 chiffres'); end if;
  if v_new ~ '^(.)\1+$' or strpos('01234567890', v_new) > 0 or strpos('09876543210', v_new) > 0 then return jsonb_build_object('ok', false, 'message', 'Code trop facile à deviner : évitez 0000 ou 1234'); end if;
  if exists (select 1 from public.sec_pins where profile_id = auth.uid()) and not public.sec_fresh() then v := public.sec_pin_check(p_old); if not (v->>'ok')::boolean then return v; end if; end if;
  insert into public.sec_pins (profile_id, hash) values (auth.uid(), extensions.crypt(v_new, extensions.gen_salt('bf', 9))) on conflict (profile_id) do update set hash = excluded.hash, fails = 0, locked_until = null, updated_at = now();
  delete from public.sec_pin_unlocks where profile_id = auth.uid();
  perform public.notif_send(auth.uid(), 'pin', 'Code PIN enregistré', 'Il sera demandé avant chaque paiement', '/compte/securite', true);
  return jsonb_build_object('ok', true);
end;
$$;
create or replace function public.sec_pin_remove(p_old text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  if not public.sec_fresh() then v := public.sec_pin_check(p_old); if not (v->>'ok')::boolean then return v; end if; end if;
  delete from public.sec_pin_unlocks where profile_id = auth.uid(); delete from public.sec_pins where profile_id = auth.uid();
  if not found then return jsonb_build_object('ok', false, 'message', 'Aucun code PIN'); end if;
  perform public.notif_send(auth.uid(), 'pin', 'Code PIN retiré', 'Vos paiements ne demandent plus de code', '/compte/securite', true);
  return jsonb_build_object('ok', true);
end;
$$;
-- La règle est posée là où l'argent sort : aucun chemin d'achat ne peut l'éviter.
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.wallet_post(uuid, bigint, wallet_entry_kind, text, uuid)'::regprocedure);
  n := replace(d, 'if p_amount = 0 then raise exception ''Montant nul''; end if;', 'if p_amount = 0 then raise exception ''Montant nul''; end if;' || E'\n  if p_kind = ''paiement'' and p_amount < 0 and p_actor = auth.uid() and not public.sec_pin_ok(p_actor) then raise exception ''Code PIN demandé : saisissez-le, puis recommencez''; end if;');
  if n = d then raise exception 'wallet_post : texte introuvable'; end if; execute n;
end $$;

-- ========================= APPAREILS ET CONNEXIONS =========================
create table public.sec_logins (session_id uuid primary key, profile_id uuid not null references public.profiles(id) on delete cascade, agent text not null, place text, first_at timestamptz not null default now());
create index sec_logins_profile_idx on public.sec_logins (profile_id, first_at);
-- Appelée à la connexion et à l'ouverture de la page. Seuls le type d'appareil et la ville approchée sont gardés, jamais l'adresse IP.
create or replace function public.sec_login_note(p_agent text, p_place text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid := public.sec_session_id(); v_agent text := left(coalesce(nullif(trim(p_agent), ''), 'Appareil inconnu'), 80); v_at timestamptz;
begin
  select created_at into v_at from auth.sessions where id = v_id and user_id = auth.uid();
  if v_at is null then return; end if;
  insert into public.sec_logins (session_id, profile_id, agent, place, first_at) values (v_id, auth.uid(), v_agent, left(nullif(trim(p_place), ''), 80), v_at) on conflict do nothing;
  if found and v_at > now() - interval '10 minutes' and exists (select 1 from public.sec_logins where profile_id = auth.uid() and session_id <> v_id) and not exists (select 1 from public.sec_logins where profile_id = auth.uid() and session_id <> v_id and agent = v_agent) then
    perform public.notif_send(auth.uid(), 'connexion:' || v_id, 'Nouvelle connexion à votre compte', v_agent || coalesce(', ' || left(nullif(trim(p_place), ''), 80), '') || '. Si ce n''est pas vous, déconnectez cet appareil et changez votre mot de passe', '/compte/securite', true);
  end if;
end;
$$;
create or replace function public.sec_devices() returns table (id uuid, agent text, place text, since timestamptz, last_at timestamptz, open boolean, here boolean)
language sql stable security definer set search_path = public as $$
  select coalesce(s.id, l.session_id), coalesce(l.agent, 'Appareil inconnu'), l.place, coalesce(s.created_at, l.first_at), coalesce(s.refreshed_at at time zone 'UTC', s.updated_at, s.created_at), s.id is not null, s.id is not distinct from public.sec_session_id()
  from (select * from auth.sessions where user_id = auth.uid() and (not_after is null or not_after > now())) s full join (select * from public.sec_logins where profile_id = auth.uid()) l on l.session_id = s.id
  order by (s.id is not null) desc, coalesce(s.created_at, l.first_at) desc limit 60
$$;
create or replace function public.sec_device_close(p_id uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  delete from auth.sessions where user_id = auth.uid() and id <> public.sec_session_id() and (p_id is null or id = p_id);          -- sans identifiant : tous les autres appareils
  get diagnostics n = row_count;
  if n = 0 and p_id is not null then raise exception 'Appareil introuvable ou déjà déconnecté'; end if;
  return n;
end;
$$;

-- ========================= VTC QUI SE RÉPÈTE =========================
create table public.vtc_series (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id),
  pickup text not null, dropoff text not null, stops text[] not null default '{}',
  category vtc_category not null,
  days int[] not null,                                  -- 1 = lundi … 7 = dimanche
  at_time time not null,
  starts_on date not null, ends_on date not null,
  passenger_name text, passenger_phone text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create index vtc_series_profile_idx on public.vtc_series (profile_id);
create table public.vtc_series_rides (series_id uuid not null references public.vtc_series(id) on delete cascade, day date not null, ride_id uuid references public.vtc_rides(id), problem text, primary key (series_id, day));
create index vtc_series_rides_ride_idx on public.vtc_series_rides (ride_id);
-- Réserve et paie les courses des 48 prochaines heures, au nom de la personne connectée.
create or replace function public.vtc_series_book(p_series uuid) returns int
language plpgsql security definer set search_path = public as $$
declare s public.vtc_series; x date; v_at timestamptz; v_id uuid; n int := 0; v_old text; v_first boolean;
begin
  select * into s from public.vtc_series where id = p_series and profile_id = auth.uid() and active for update;
  if not found then return 0; end if;
  for x in select g::date from generate_series((now() at time zone 'Africa/Abidjan')::date, (now() at time zone 'Africa/Abidjan')::date + 2, interval '1 day') g loop
    v_at := (x + s.at_time) at time zone 'Africa/Abidjan';
    if x < s.starts_on or x > s.ends_on or not extract(isodow from x)::int = any (s.days) or v_at < now() + interval '46 minutes' or v_at > now() + interval '48 hours' then continue; end if;
    if exists (select 1 from public.vtc_series_rides where series_id = s.id and day = x and ride_id is not null) then continue; end if;
    begin
      v_id := public.vtc_book(s.pickup, s.dropoff, s.category, s.stops, v_at, s.passenger_name, s.passenger_phone);
      insert into public.vtc_series_rides (series_id, day, ride_id) values (s.id, x, v_id) on conflict (series_id, day) do update set ride_id = excluded.ride_id, problem = null;
      n := n + 1;
      if public.sys_on() then perform public.notif_send(s.profile_id, 'serie-vtc:' || s.id || x, 'Course répétée réservée pour le ' || public.notif_at(v_at), s.pickup || ' → ' || s.dropoff || '. Vous pouvez l''annuler', '/vtc', true); end if;
    exception when raise_exception then
      if sqlerrm like 'Code PIN%' then raise; end if;
      select problem into v_old from public.vtc_series_rides where series_id = s.id and day = x; v_first := v_old is distinct from sqlerrm;
      insert into public.vtc_series_rides (series_id, day, problem) values (s.id, x, sqlerrm) on conflict (series_id, day) do update set problem = excluded.problem;
      if v_first then perform public.notif_send(s.profile_id, 'serie-vtc:' || s.id || x, 'Course du ' || to_char(x, 'DD/MM') || ' pas encore réservée', sqlerrm || '. Nous réessayons jusqu''à 45 minutes avant', '/vtc/series', true); end if;
    end;
  end loop;
  return n;
end;
$$;
create or replace function public.vtc_series_create(p_pickup text, p_dropoff text, p_category vtc_category, p_stops text[], p_days int[], p_time time, p_start date, p_end date, p_name text default null, p_phone text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_id uuid; v_today date := (now() at time zone 'Africa/Abidjan')::date; v_name text := nullif(trim(coalesce(p_name, '')), ''); v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '[ .-]', '', 'g'), ''); v_n int;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  perform public.vtc_trip_km(p_pickup, p_dropoff, coalesce(p_stops, '{}'));                 -- quartiers et arrêts valides
  if p_category is null then raise exception 'Choisissez une catégorie'; end if;
  if coalesce(cardinality(p_days), 0) = 0 or not p_days <@ '{1,2,3,4,5,6,7}'::int[] then raise exception 'Choisissez au moins un jour de la semaine'; end if;
  if p_time is null then raise exception 'Indiquez l''heure'; end if;
  if p_start is null or p_end is null or p_start < v_today or p_end < p_start or p_end > v_today + 92 then raise exception 'Choisissez des dates à venir, sur trois mois au plus'; end if;
  if not exists (select 1 from generate_series(p_start, least(p_end, p_start + 6), interval '1 day') g where extract(isodow from g)::int = any (p_days)) then raise exception 'Aucun de ces jours ne tombe entre ces deux dates'; end if;
  if v_name is not null or v_phone is not null then
    if length(coalesce(v_name, '')) not between 2 and 60 then raise exception 'Indiquez le nom de la personne transportée'; end if;
    if coalesce(v_phone, '') !~ '^\+?[0-9]{8,15}$' then raise exception 'Numéro de téléphone de la personne invalide'; end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('serie' || v_uid::text));
  if (select count(*) from public.vtc_series where profile_id = v_uid and active and ends_on >= v_today) >= 5 then raise exception 'Cinq courses répétées au maximum : arrêtez-en une d''abord'; end if;
  insert into public.vtc_series (profile_id, pickup, dropoff, stops, category, days, at_time, starts_on, ends_on, passenger_name, passenger_phone)
  values (v_uid, p_pickup, p_dropoff, coalesce(p_stops, '{}'), p_category, (select array_agg(distinct d order by d) from unnest(p_days) d), p_time, p_start, p_end, v_name, v_phone) returning id into v_id;
  v_n := public.vtc_series_book(v_id);
  return jsonb_build_object('id', v_id, 'booked', v_n);
end;
$$;
create or replace function public.vtc_series_stop(p_series uuid, p_cancel boolean default false) returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  update public.vtc_series set active = false where id = p_series and profile_id = auth.uid() and active; if not found then raise exception 'Course répétée introuvable ou déjà arrêtée'; end if;
  if coalesce(p_cancel, false) then
    for r in select v.id from public.vtc_series_rides x join public.vtc_rides v on v.id = x.ride_id where x.series_id = p_series and v.status in ('demande', 'acceptee') and not v.launched loop perform public.vtc_cancel_ride(r.id); n := n + 1; end loop;
  end if;
  return n;
end;
$$;
create or replace function public.vtc_series_list() returns table (id uuid, pickup text, dropoff text, stops text[], category vtc_category, days int[], at_time time, starts_on date, ends_on date, passenger_name text, active boolean, price_fcfa int, booked int, problem text)
language sql stable security definer set search_path = public as $$
  select s.id, s.pickup, s.dropoff, s.stops, s.category, s.days, s.at_time, s.starts_on, s.ends_on, s.passenger_name, s.active and s.ends_on >= (now() at time zone 'Africa/Abidjan')::date, public.vtc_price_km(public.vtc_trip_km(s.pickup, s.dropoff, s.stops), s.category),
         (select count(*)::int from public.vtc_series_rides x where x.series_id = s.id and x.ride_id is not null), (select x.problem from public.vtc_series_rides x where x.series_id = s.id and x.ride_id is null and x.day >= (now() at time zone 'Africa/Abidjan')::date order by x.day limit 1)
  from public.vtc_series s where s.profile_id = auth.uid() order by s.active desc, s.created_at desc limit 30
$$;
create or replace function public.vtc_series_run() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; v_sub text := coalesce(current_setting('request.jwt.claim.sub', true), '');
begin
  if not public.sys_on() then raise exception 'Réservé à la tâche automatique'; end if;
  for r in select s.id, s.profile_id from public.vtc_series s join public.profiles p on p.id = s.profile_id and p.status = 'actif' where s.active and s.ends_on >= (now() at time zone 'Africa/Abidjan')::date and s.starts_on <= (now() at time zone 'Africa/Abidjan')::date + 2 loop
    perform set_config('request.jwt.claim.sub', r.profile_id::text, true);                                 -- la course est réservée au nom de son propriétaire
    begin n := n + public.vtc_series_book(r.id); exception when others then raise warning 'course répétée % : %', r.id, sqlerrm; end;
  end loop;
  perform set_config('request.jwt.claim.sub', v_sub, true);
  return n;
end;
$$;

-- ========================= GARE : QUAIS ET OBJETS TROUVÉS =========================
alter table public.bus_departures add column quay text;
create or replace function public.bus_set_quay(p_departure uuid, p_quay text) returns int
language plpgsql security definer set search_path = public as $$
declare d public.bus_departures; v text := nullif(trim(coalesce(p_quay, '')), ''); r record; n int := 0;
begin
  if not public.bus_can_run(p_departure) then raise exception 'Réservé à la compagnie ou au chauffeur du départ'; end if;
  select * into d from public.bus_departures where id = p_departure for update;
  if d.status <> 'programme' then raise exception 'Ce départ est déjà parti ou clos'; end if;
  if length(v) > 12 then raise exception 'Quai : 12 caractères au plus'; end if;
  if v is not distinct from d.quay then return 0; end if;
  update public.bus_departures set quay = v where id = p_departure;
  if v is null then return 0; end if;
  for r in select id, passenger_id from public.bus_bookings where departure_id = p_departure and status = 'confirme' loop
    perform public.notif_send(r.passenger_id, 'quai:' || r.id, case when d.quay is null then 'Votre autocar part du quai ' || v else 'Changement de quai : ' || v end, d.origin || ' → ' || d.destination || ', ' || public.notif_at(d.departs_at + make_interval(mins => d.delay_min)), '/autocar/billets/' || r.id);
    n := n + 1;
  end loop;
  return n;
end;
$$;
create table public.bus_lost (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.bus_companies(id),
  booking_id uuid references public.bus_bookings(id),                    -- null : objet trouvé sans propriétaire connu
  description text not null,
  status text not null default 'declare' check (status in ('declare', 'retrouve', 'non_trouve', 'rendu')),
  answer text, shelf text, returned_to text,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index bus_lost_company_idx on public.bus_lost (company_id, status); create index bus_lost_booking_idx on public.bus_lost (booking_id);
create or replace function public.bus_lost_declare(p_booking uuid, p_description text) returns void
language plpgsql security definer set search_path = public as $$
declare x record; v_id uuid; v text := trim(coalesce(p_description, ''));
begin
  select b.status, d.arrives_at, d.company_id, c.owner_id, d.origin || ' → ' || d.destination as route into x from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id join public.bus_companies c on c.id = d.company_id where b.id = p_booking and b.passenger_id = auth.uid() for update of b;
  if not found or x.status not in ('embarque', 'arrive') then raise exception 'Voyage introuvable ou pas encore fait'; end if;
  if x.arrives_at < now() - interval '30 days' then raise exception 'La déclaration est possible 30 jours après le voyage'; end if;
  if length(v) not between 5 and 300 then raise exception 'Décrivez l''objet en 5 à 300 caractères'; end if;
  if (select count(*) from public.bus_lost where booking_id = p_booking) >= 3 then raise exception 'Trois objets maximum par voyage'; end if;
  insert into public.bus_lost (company_id, booking_id, description) values (x.company_id, p_booking, v) returning id into v_id;
  perform public.notif_send(x.owner_id, 'objet-car:' || v_id, 'Objet perdu déclaré par un voyageur', x.route || ' · ' || v, '/autocar/gare');
  perform public.notif_send(s.profile_id, 'objet-car:' || v_id, 'Objet perdu déclaré par un voyageur', x.route || ' · ' || v, '/autocar/gare') from public.bus_staff s where s.company_id = x.company_id;
end;
$$;
create or replace function public.bus_lost_found(p_description text, p_shelf text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_company uuid := (select id from public.bus_my_space()); v text := trim(coalesce(p_description, ''));
begin
  if v_company is null then raise exception 'Réservé à l''équipe de la compagnie'; end if;
  if length(v) not between 5 and 300 then raise exception 'Décrivez l''objet en 5 à 300 caractères'; end if;
  insert into public.bus_lost (company_id, description, status, shelf) values (v_company, v, 'retrouve', left(nullif(trim(coalesce(p_shelf, '')), ''), 30));
end;
$$;
create or replace function public.bus_lost_answer(p_id uuid, p_found boolean, p_note text default null, p_shelf text default null) returns void
language plpgsql security definer set search_path = public as $$
declare i public.bus_lost; v_note text := nullif(left(trim(coalesce(p_note, '')), 300), '');
begin
  select * into i from public.bus_lost where id = p_id and company_id = (select id from public.bus_my_space()) for update;
  if not found or i.booking_id is null or i.status not in ('declare', 'non_trouve') then raise exception 'Objet introuvable ou déjà traité'; end if;
  if p_found is null then raise exception 'Répondez par trouvé ou pas trouvé'; end if;
  if p_found and v_note is null then raise exception 'Indiquez où et quand le voyageur peut récupérer son objet'; end if;
  update public.bus_lost set status = case when p_found then 'retrouve' else 'non_trouve' end, answer = v_note, shelf = left(nullif(trim(coalesce(p_shelf, '')), ''), 30), updated_at = now() where id = p_id;
  perform public.notif_send((select passenger_id from public.bus_bookings where id = i.booking_id), 'objet-car:' || p_id, case when p_found then 'Votre objet est retrouvé' else 'La compagnie n''a pas trouvé votre objet' end, i.description || coalesce('. ' || v_note, ''), '/autocar/billets/' || i.booking_id);
end;
$$;
create or replace function public.bus_lost_returned(p_id uuid, p_to text) returns void
language plpgsql security definer set search_path = public as $$
declare i public.bus_lost;
begin
  if length(trim(coalesce(p_to, ''))) not between 2 and 80 then raise exception 'Indiquez à qui l''objet est rendu'; end if;
  update public.bus_lost set status = 'rendu', returned_to = trim(p_to), shelf = null, updated_at = now() where id = p_id and company_id = (select id from public.bus_my_space()) and status = 'retrouve' returning * into i;
  if not found then raise exception 'Objet introuvable ou pas encore retrouvé'; end if;
  if i.booking_id is not null then perform public.notif_send((select passenger_id from public.bus_bookings where id = i.booking_id), 'objet-car:' || p_id, 'Objet rendu', i.description || ', remis à ' || trim(p_to), '/autocar/billets/' || i.booking_id); end if;
end;
$$;
create or replace function public.bus_lost_company() returns table (id uuid, description text, status text, answer text, shelf text, returned_to text, created_at timestamptz, passenger text, phone text, route text, departs_at timestamptz, seats text)
language sql stable security definer set search_path = public as $$
  select l.id, l.description, l.status, l.answer, l.shelf, l.returned_to, l.created_at, p.full_name, case when l.status in ('declare', 'retrouve') then p.phone end, d.origin || ' → ' || d.destination, d.departs_at, (select string_agg(s.seat_no::text, ', ' order by s.seat_no) from public.bus_booking_seats s where s.booking_id = l.booking_id and s.active)
  from public.bus_lost l left join public.bus_bookings b on b.id = l.booking_id left join public.profiles p on p.id = b.passenger_id left join public.bus_departures d on d.id = b.departure_id
  where l.company_id = (select id from public.bus_my_space()) order by array_position(array['declare', 'retrouve', 'non_trouve', 'rendu'], l.status), l.created_at desc limit 100
$$;
create or replace function public.bus_lost_mine(p_booking uuid) returns table (id uuid, description text, status text, answer text)
language sql stable security definer set search_path = public as $$ select l.id, l.description, l.status, l.answer from public.bus_lost l join public.bus_bookings b on b.id = l.booking_id where l.booking_id = p_booking and b.passenger_id = auth.uid() order by l.created_at $$;

-- ========================= FRET : ENTRETIEN DES CAMIONS =========================
create table public.fret_maintenance (
  id uuid primary key default gen_random_uuid(),
  truck_id uuid not null references public.fret_trucks(id),
  kind text not null check (kind in ('entretien', 'vidange', 'pneus', 'freins', 'controle_technique', 'reparation', 'autre')),
  due_on date not null, done_on date, cost_fcfa int not null default 0, note text, reminded boolean not null default false,
  created_at timestamptz not null default now()
);
create index fret_maintenance_truck_idx on public.fret_maintenance (truck_id);
alter table public.vtc_maintenance add column reminded boolean not null default false;
create or replace function public.fret_maint_add(p_truck uuid, p_kind text, p_due date, p_cost int, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.fret_trucks where id = p_truck and owner_id = auth.uid()) then raise exception 'Camion introuvable'; end if;
  if p_kind is null or p_kind not in ('entretien', 'vidange', 'pneus', 'freins', 'controle_technique', 'reparation', 'autre') then raise exception 'Choisissez un type d''entretien'; end if;
  if p_due is null or p_due not between current_date - 365 and current_date + 730 then raise exception 'Date d''entretien invalide'; end if;
  if coalesce(p_cost, 0) not between 0 and 100000000 then raise exception 'Coût invalide'; end if;
  insert into public.fret_maintenance (truck_id, kind, due_on, cost_fcfa, note) values (p_truck, p_kind, p_due, coalesce(p_cost, 0), nullif(left(trim(coalesce(p_note, '')), 200), ''));
end;
$$;
create or replace function public.fret_maint_done(p_id uuid, p_done date, p_cost int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_done is null or p_done > current_date or p_done < current_date - 365 then raise exception 'Date de réalisation invalide'; end if;
  if p_cost is null or p_cost not between 0 and 100000000 then raise exception 'Coût invalide'; end if;
  update public.fret_maintenance m set done_on = p_done, cost_fcfa = p_cost from public.fret_trucks t where m.id = p_id and t.id = m.truck_id and t.owner_id = auth.uid() and m.done_on is null;
  if not found then raise exception 'Entretien introuvable ou déjà effectué'; end if;
end;
$$;
create or replace function public.fret_maint_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$ begin delete from public.fret_maintenance m using public.fret_trucks t where m.id = p_id and t.id = m.truck_id and t.owner_id = auth.uid(); if not found then raise exception 'Entretien introuvable'; end if; end; $$;
create or replace function public.fret_maint_list() returns table (id uuid, truck_id uuid, plate text, kind text, due_on date, done_on date, cost_fcfa int, note text)
language sql stable security definer set search_path = public as $$
  select m.id, m.truck_id, t.plate, m.kind, m.due_on, m.done_on, m.cost_fcfa, m.note from public.fret_maintenance m join public.fret_trucks t on t.id = m.truck_id where t.owner_id = auth.uid() order by m.done_on is not null, case when m.done_on is null then m.due_on end, m.done_on desc limit 200
$$;
-- Rappel une semaine avant, pour les camions et pour les VTC.
create or replace function public.maint_remind() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in update public.fret_maintenance m set reminded = true from public.fret_trucks t where t.id = m.truck_id and m.done_on is null and not m.reminded and m.due_on <= current_date + 7 returning m.id, m.due_on, t.owner_id, t.plate loop
    perform public.notif_send(r.owner_id, 'entretien:' || r.id, 'Entretien à faire : ' || r.plate, 'Prévu le ' || to_char(r.due_on, 'DD/MM/YYYY'), public.fret_home(r.owner_id), true); n := n + 1; end loop;
  for r in update public.vtc_maintenance m set reminded = true from public.vtc_vehicles v where v.id = m.vehicle_id and m.done_on is null and not m.reminded and m.due_on <= current_date + 7 returning m.id, m.due_on, v.owner_id, v.plate loop
    perform public.notif_send(r.owner_id, 'entretien:' || r.id, 'Entretien à faire : ' || r.plate, 'Prévu le ' || to_char(r.due_on, 'DD/MM/YYYY'), '/vtc/flotte', true); n := n + 1; end loop;
  return n;
end;
$$;

-- ========================= BOÎTE À IDÉES =========================
create table public.ideas (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  topic text not null check (topic in ('covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports', 'application', 'autre')),
  body text not null,
  status text not null default 'nouvelle' check (status in ('nouvelle', 'etudiee', 'prevue', 'faite', 'refusee')),
  answer text, published boolean not null default false,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index ideas_profile_idx on public.ideas (profile_id); create index ideas_public_idx on public.ideas (published, created_at);
create table public.idea_votes (idea_id uuid not null references public.ideas(id) on delete cascade, profile_id uuid not null references public.profiles(id) on delete cascade, primary key (idea_id, profile_id));
create or replace function public.idea_send(p_topic text, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare v text := trim(coalesce(p_body, '')); v_id uuid;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Connexion requise'; end if;
  if p_topic is null or p_topic not in ('covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports', 'application', 'autre') then raise exception 'Choisissez un sujet'; end if;
  if length(v) not between 10 and 600 then raise exception 'Idée de 10 à 600 caractères'; end if;
  if (select count(*) from public.ideas where profile_id = auth.uid() and created_at > now() - interval '24 hours') >= 5 then raise exception 'Cinq idées par jour au maximum : merci, revenez demain'; end if;
  insert into public.ideas (profile_id, topic, body) values (auth.uid(), p_topic, v) returning id into v_id;
  perform public.notif_team('idee:' || v_id, 'Nouvelle idée d''un client', left(v, 200), '/admin/idees');
end;
$$;
create or replace function public.idea_vote(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.ideas where id = p_id and published and profile_id <> auth.uid()) then raise exception 'Idée introuvable'; end if;
  delete from public.idea_votes where idea_id = p_id and profile_id = auth.uid(); if found then return; end if;
  insert into public.idea_votes values (p_id, auth.uid());
end;
$$;
-- Une idée n'est visible des autres qu'après l'accord de l'équipe, et toujours sans nom.
create or replace function public.idea_list() returns table (id uuid, topic text, body text, status text, answer text, published boolean, mine boolean, voted boolean, votes int, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select i.id, i.topic, i.body, i.status, i.answer, i.published, i.profile_id = auth.uid(), exists (select 1 from public.idea_votes v where v.idea_id = i.id and v.profile_id = auth.uid()), n.c, i.created_at
  from public.ideas i cross join lateral (select count(*)::int c from public.idea_votes v where v.idea_id = i.id) n where auth.uid() is not null and (i.published or i.profile_id = auth.uid()) order by i.profile_id = auth.uid() desc, n.c desc, i.created_at desc limit 100
$$;
create or replace function public.idea_team_list() returns table (id uuid, topic text, body text, status text, answer text, published boolean, votes int, author text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select i.id, i.topic, i.body, i.status, i.answer, i.published, (select count(*)::int from public.idea_votes v where v.idea_id = i.id), p.full_name, i.created_at from public.ideas i join public.profiles p on p.id = i.profile_id where public.is_moderator() order by i.status = 'nouvelle' desc, i.created_at desc limit 200
$$;
create or replace function public.idea_decide(p_id uuid, p_status text, p_answer text, p_published boolean) returns void
language plpgsql security definer set search_path = public as $$
declare i public.ideas; v text := nullif(left(trim(coalesce(p_answer, '')), 600), '');
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_status is null or p_status not in ('nouvelle', 'etudiee', 'prevue', 'faite', 'refusee') then raise exception 'Choisissez un état'; end if;
  if p_status = 'refusee' and v is null then raise exception 'Expliquez pourquoi l''idée n''est pas retenue'; end if;
  select * into i from public.ideas where id = p_id for update; if not found then raise exception 'Idée introuvable'; end if;
  update public.ideas set status = p_status, answer = v, published = coalesce(p_published, false), updated_at = now() where id = p_id;
  if p_status <> i.status or v is distinct from i.answer then
    perform public.notif_send(i.profile_id, 'idee:' || p_id, case p_status when 'prevue' then 'Votre idée est prévue' when 'faite' then 'Votre idée est faite, merci' when 'refusee' then 'Réponse à votre idée' when 'etudiee' then 'Votre idée est à l''étude' else 'Réponse à votre idée' end, coalesce(v, left(i.body, 200)), '/idees');
  end if;
end;
$$;

-- ========================= TÂCHES AUTOMATIQUES =========================
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.sys_tick()'::regprocedure);
  n := replace(d, '''rental_sweep'', ''tp_sweep'']', '''rental_sweep'', ''tp_sweep'', ''vtc_series_run'', ''maint_remind'']');
  n := replace(n, 'delete from public.bus_holds where expires_at < now() - interval ''1 hour'';', 'delete from public.bus_holds where expires_at < now() - interval ''1 hour'';' || E'\n  delete from public.sec_pin_unlocks where until < now() - interval ''1 hour'';\n  delete from public.sec_logins l where first_at < now() - interval ''90 days'' and not exists (select 1 from auth.sessions s where s.id = l.session_id);');
  if strpos(n, 'maint_remind') = 0 or strpos(n, 'sec_logins') = 0 then raise exception 'sys_tick : texte introuvable'; end if; execute n;
end $$;

-- ========================= DROITS =========================
do $$
declare t text; f record;
begin
  foreach t in array array['sec_pins', 'sec_pin_unlocks', 'sec_logins', 'vtc_series', 'vtc_series_rides', 'bus_lost', 'fret_maintenance', 'ideas', 'idea_votes'] loop
    execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from anon, authenticated', t); end loop;
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'sec\_pin\_%' or p.proname like 'vtc\_series\_%' or p.proname like 'bus\_lost\_%' or p.proname like 'fret\_maint\_%' or p.proname like 'idea\_%'
      or p.proname in ('sec_session_id', 'sec_fresh', 'sec_login_note', 'sec_devices', 'sec_device_close', 'bus_set_quay', 'maint_remind')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('sec_session_id', 'sec_fresh', 'sec_pin_ok', 'vtc_series_run', 'vtc_series_book', 'maint_remind') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
