-- Lot 28 (2/2) — Coursiers salariés et tournées, documents et note du chauffeur d'autocar, suspension d'un service.
-- Hypothèses à valider : un colis d'une compagnie qui a un coursier salarié dans la ville lui est réservé 2 h (moins si le créneau
-- approche), puis il est proposé aux indépendants ; la compagnie reçoit le prix de la course, le salarié ne voit pas les montants ;
-- un chauffeur d'autocar doit avoir son permis et son certificat médical validés avant d'être affecté à un nouveau départ ;
-- un service suspendu refuse les nouveaux achats, ce qui est déjà payé va à son terme.

insert into public.role_catalog (role, label, required_docs, sort_order) values ('chauffeur_autocar', 'Chauffeur d''autocar', array['Permis de conduire', 'Certificat médical'], 12);
create or replace function public.doc_needs_expiry(p_label text) returns boolean
language sql immutable set search_path = public as $$
  select p_label like 'Assurance%' or p_label like 'Permis%' or p_label in ('Visite technique', 'Licence de transport', 'Autorisation de l''autorité', 'Certificat médical')
$$;

-- ========================= SERVICES SUSPENDUS =========================
create table public.service_closures (
  service text primary key check (service in ('covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports')),
  reason text not null,
  until timestamptz,                                   -- vide : jusqu'à la réouverture par l'équipe
  closed_by uuid not null references public.profiles(id),
  closed_at timestamptz not null default now()
);
-- Lisible par tous, même sans compte : un visiteur doit savoir qu'un service est suspendu.
create or replace function public.svc_closed() returns table (service text, reason text, until timestamptz)
language sql stable security definer set search_path = public as $$ select c.service, c.reason, c.until from public.service_closures c where c.until is null or c.until > now() order by c.service $$;
create or replace function public.svc_name(p text) returns text
language sql immutable set search_path = public as $$
  select case p when 'covoiturage' then 'Covoiturage' when 'autocar' then 'Autocar' when 'vtc' then 'VTC' when 'colis' then 'Colis' when 'fret' then 'Fret' when 'location' then 'Location' when 'transports' then 'Transports publics' end $$;
create or replace function public.svc_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  select s.reason into v from public.svc_closed() s where s.service = tg_argv[0];
  if found then raise exception 'Service % suspendu pour le moment : %', public.svc_name(tg_argv[0]), v; end if;
  return new;
end;
$$;
create trigger a_svc_guard before insert on public.carpool_bookings for each row execute function public.svc_guard('covoiturage');
create trigger a_svc_guard before insert on public.bus_bookings for each row execute function public.svc_guard('autocar');
create trigger a_svc_guard before insert on public.vtc_rides for each row execute function public.svc_guard('vtc');
create trigger a_svc_guard before insert on public.colis_parcels for each row execute function public.svc_guard('colis');
create trigger a_svc_guard before insert on public.fret_missions for each row execute function public.svc_guard('fret');
create trigger a_svc_guard before insert on public.rental_bookings for each row execute function public.svc_guard('location');
create trigger a_svc_guard before insert on public.tp_passes for each row execute function public.svc_guard('transports');

-- Prévient les professionnels du service.
create or replace function public.svc_tell(p_service text, p_title text, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in select distinct x.profile_id from public.profile_roles x where x.status = 'actif' and x.role::text = any (case p_service
      when 'covoiturage' then array['conducteur_covoiturage'] when 'autocar' then array['compagnie', 'chauffeur_autocar'] when 'vtc' then array['chauffeur_vtc', 'flotte_vtc'] when 'colis' then array['compagnie', 'coursier', 'point_relais']
      when 'fret' then array['chauffeur_fret', 'flotte_fret', 'chauffeur_fret_salarie'] when 'location' then array['loueur'] else array['operateur_tp'] end) loop
    perform public.notif_send(r.profile_id, 'service:' || p_service, p_title, p_body, '/' || p_service);
  end loop;
end;
$$;
create or replace function public.svc_close(p_service text, p_reason text, p_until timestamptz default null) returns void
language plpgsql security definer set search_path = public as $$
declare v text := left(trim(coalesce(p_reason, '')), 200);
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if public.svc_name(p_service) is null then raise exception 'Service inconnu'; end if;
  if length(v) < 5 then raise exception 'Écrivez le motif : il est affiché aux clients'; end if;
  if p_until is not null and p_until < now() + interval '5 minutes' then raise exception 'La réouverture doit être dans le futur'; end if;
  insert into public.service_closures (service, reason, until, closed_by) values (p_service, v, p_until, auth.uid())
  on conflict (service) do update set reason = excluded.reason, until = excluded.until, closed_by = excluded.closed_by, closed_at = now();
  perform public.log_admin('service suspendu', null, public.svc_name(p_service) || ' : ' || v);
  perform public.svc_tell(p_service, 'Service suspendu : ' || public.svc_name(p_service), v || case when p_until is null then '' else ' (jusqu''au ' || public.notif_at(p_until) || ')' end);
end;
$$;
create or replace function public.svc_open(p_service text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  delete from public.service_closures where service = p_service;
  if not found then raise exception 'Ce service est déjà ouvert'; end if;
  perform public.log_admin('service rouvert', null, public.svc_name(p_service));
  perform public.svc_tell(p_service, 'Service rouvert : ' || public.svc_name(p_service), '');
end;
$$;
-- Réouverture prévue et atteinte : on range et on prévient.
create or replace function public.svc_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in delete from public.service_closures where until <= now() returning service loop
    perform public.svc_tell(r.service, 'Service rouvert : ' || public.svc_name(r.service), ''); n := n + 1;
  end loop;
  return n;
end;
$$;

-- ========================= CHAUFFEUR D'AUTOCAR =========================
-- Ce qui empêche une nouvelle affectation (vide si tout va bien).
create or replace function public.bus_driver_problem(p_driver uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v text; v_bad text[];
begin
  if not exists (select 1 from public.profiles where id = p_driver and status = 'actif') then return 'Compte bloqué'; end if;
  select status::text into v from public.profile_roles where profile_id = p_driver and role = 'chauffeur_autocar';
  if v is null then return 'Documents à déposer dans Mon compte'; elsif v = 'en_attente' then return 'Documents en cours de vérification'; elsif v = 'refuse' then return 'Documents refusés'; elsif v <> 'actif' then return 'Rôle suspendu'; end if;
  v_bad := public.doc_blocked(p_driver, 'role', 'chauffeur_autocar');
  return case when v_bad is not null then 'Document expiré ou refusé' end;
end;
$$;
create or replace function public.bus_driver_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  if new.driver_id is null or (tg_op = 'UPDATE' and new.driver_id is not distinct from old.driver_id) then return new; end if;
  v := public.bus_driver_problem(new.driver_id);
  if v is not null then raise exception 'Ce chauffeur ne peut pas être affecté : %', v; end if;
  return new;
end;
$$;
create trigger bus_driver_guard before insert or update of driver_id on public.bus_departures for each row execute function public.bus_driver_guard();

alter table public.bus_ratings add column driver_id uuid references public.profiles(id), add column driver_stars int check (driver_stars between 1 and 5);
create index bus_ratings_driver_idx on public.bus_ratings (driver_id) where driver_stars is not null;
drop function public.bus_rate(uuid, int, text);
create function public.bus_rate(p_booking uuid, p_stars int, p_comment text default '', p_driver_stars int default null) returns void
language plpgsql security definer set search_path = public as $$
declare d record; v text := public.bus_text_check(p_comment);
begin
  select b.status, x.arrives_at, x.company_id, x.driver_id, x.origin || ' → ' || x.destination as route, c.owner_id into d from public.bus_bookings b join public.bus_departures x on x.id = b.departure_id join public.bus_companies c on c.id = x.company_id where b.id = p_booking and b.passenger_id = auth.uid();
  if not found then raise exception 'Billet introuvable'; end if;
  if d.status <> 'arrive' then raise exception 'Vous pourrez noter ce voyage après l''arrivée'; end if;
  if d.arrives_at < now() - interval '30 days' then raise exception 'La note est possible 30 jours après l''arrivée'; end if;
  if p_stars is null or p_stars not between 1 and 5 or p_driver_stars not between 1 and 5 then raise exception 'Note de 1 à 5'; end if;
  if d.driver_id = auth.uid() then p_driver_stars := null; end if;                   -- on ne se note pas soi-même
  insert into public.bus_ratings (booking_id, company_id, stars, comment, driver_id, driver_stars) values (p_booking, d.company_id, p_stars, v, d.driver_id, case when d.driver_id is not null then p_driver_stars end);
  perform public.notif_send(d.owner_id, 'note-autocar:' || p_booking, 'Nouvelle note : ' || p_stars || ' sur 5', d.route || case when v = '' then '' else ' · ' || v end, '/autocar/compagnie');
  if p_driver_stars is not null and d.driver_id is distinct from d.owner_id then perform public.notif_send(d.driver_id, 'note-conduite:' || p_booking, 'Nouvelle note : ' || p_driver_stars || ' sur 5', d.route, '/autocar/chauffeur'); end if;
exception when unique_violation then raise exception 'Vous avez déjà noté ce voyage';
end;
$$;
-- Un chauffeur a-t-il conduit ce voyage ? Sert à proposer sa note.
create or replace function public.bus_has_driver(p_booking uuid) returns boolean
language sql stable security definer set search_path = public as $$ select exists (select 1 from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id where b.id = p_booking and b.passenger_id = auth.uid() and d.driver_id is not null) $$;
create or replace function public.bus_driver_figures(p_driver uuid, p_company uuid default null) returns table (stars numeric, ratings int, trips int, passengers int, on_time int)
language sql stable security definer set search_path = public as $$
  select (select round(avg(r.driver_stars), 1) from public.bus_ratings r where r.driver_id = p_driver and (p_company is null or r.company_id = p_company)), (select count(r.driver_stars)::int from public.bus_ratings r where r.driver_id = p_driver and (p_company is null or r.company_id = p_company)),
    count(*)::int, coalesce(sum((select count(*) from public.bus_booking_seats s join public.bus_bookings b on b.id = s.booking_id where b.departure_id = d.id and s.boarded_at is not null)), 0)::int, count(*) filter (where d.delay_min <= 15)::int
  from public.bus_departures d where d.driver_id = p_driver and d.status = 'termine' and d.departs_at > now() - interval '30 days' and (p_company is null or d.company_id = p_company)
$$;
create or replace function public.bus_my_driving() returns table (companies text, problem text, stars numeric, ratings int, trips int, passengers int, on_time int)
language sql stable security definer set search_path = public as $$
  select (select string_agg(c.name, ', ' order by c.name) from public.bus_drivers x join public.bus_companies c on c.id = x.company_id where x.profile_id = auth.uid()), public.bus_driver_problem(auth.uid()), f.*
  from public.bus_driver_figures(auth.uid()) f where exists (select 1 from public.bus_drivers where profile_id = auth.uid()) or exists (select 1 from public.profile_roles where profile_id = auth.uid() and role = 'chauffeur_autocar')
$$;
-- Pour la compagnie : l'état du dossier, jamais les pièces elles-mêmes.
create or replace function public.bus_driver_cards() returns table (id uuid, problem text, stars numeric, ratings int, trips int, passengers int, on_time int)
language sql stable security definer set search_path = public as $$
  select x.profile_id, public.bus_driver_problem(x.profile_id), f.* from public.bus_drivers x cross join lateral public.bus_driver_figures(x.profile_id, x.company_id) f where x.company_id = public.bus_my_company()
$$;

-- ========================= COURSIERS SALARIÉS =========================
create table public.colis_staff (
  profile_id uuid primary key references public.profiles(id),
  company_id uuid not null references public.bus_companies(id),
  city text not null check (city in ('Abidjan', 'Bouaké', 'Korhogo', 'San Pédro', 'Yamoussoukro')),
  vehicle text not null check (vehicle in ('moto', 'camionnette')),
  plate text not null,
  active boolean not null default true,                -- faux : en congé
  created_at timestamptz not null default now()
);
create index colis_staff_company_idx on public.colis_staff (company_id);
alter table public.colis_legs
  add column company_id uuid references public.bus_companies(id),   -- rempli : confié à un coursier salarié de cette compagnie
  add column round_day date, add column round_pos int,
  add column kept_until timestamptz;                   -- réservé à la compagnie jusque-là
create index colis_legs_round_idx on public.colis_legs (company_id, round_day) where company_id is not null;
create index colis_legs_kept_idx on public.colis_legs (kept_until) where kept_until is not null;

-- Ma compagnie, pour le propriétaire, un gestionnaire ou un agent de gare au compte actif.
create or replace function public.colis_station() returns uuid
language sql stable security definer set search_path = public as $$
  select s.id from public.bus_my_space() s where exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') limit 1 $$;
create or replace function public.colis_staff_problem(p_profile uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v text;
begin
  if not exists (select 1 from public.profiles where id = p_profile and status = 'actif') then return 'Compte bloqué'; end if;
  select status::text into v from public.profile_roles where profile_id = p_profile and role = 'coursier';
  if v is null then return 'Documents à déposer dans Mon compte'; elsif v = 'en_attente' then return 'Documents en cours de vérification'; elsif v = 'refuse' then return 'Documents refusés'; elsif v <> 'actif' then return 'Rôle suspendu'; end if;
  return case when public.doc_blocked(p_profile, 'role', 'coursier') is not null then 'Document expiré ou refusé' end;
end;
$$;
create or replace function public.colis_staff_save(p_email text, p_profile uuid, p_city text, p_vehicle text, p_plate text) returns void
language plpgsql security definer set search_path = public as $$
declare v_company uuid := public.bus_my_company(); v_who uuid := p_profile;
begin
  if v_company is null then raise exception 'Réservé au propriétaire ou au gestionnaire de la compagnie'; end if;
  if v_who is null then
    select id into v_who from auth.users where lower(email) = lower(trim(p_email));
    if v_who is null then raise exception 'Aucun compte Transvia avec cet e-mail : la personne doit d''abord s''inscrire'; end if;
    if exists (select 1 from public.colis_staff where profile_id = v_who and company_id <> v_company) then raise exception 'Cette personne travaille déjà pour une autre compagnie'; end if;
  elsif not exists (select 1 from public.colis_staff where profile_id = v_who and company_id = v_company) then raise exception 'Personne introuvable dans votre équipe';
  end if;
  if p_city is null or p_city not in ('Abidjan', 'Bouaké', 'Korhogo', 'San Pédro', 'Yamoussoukro') then raise exception 'Choisissez la ville'; end if;
  if p_vehicle is null or p_vehicle not in ('moto', 'camionnette') then raise exception 'Choisissez moto ou camionnette'; end if;
  if length(trim(coalesce(p_plate, ''))) not between 3 and 20 then raise exception 'Indiquez la plaque'; end if;
  if exists (select 1 from public.colis_staff s join public.colis_legs l on l.courier_id = s.profile_id and l.company_id = s.company_id and l.status in ('prise', 'recupere', 'retour') where s.profile_id = v_who and (s.city, s.vehicle) is distinct from (p_city, p_vehicle)) then
    raise exception 'Ce coursier a encore des colis : attendez la fin de sa tournée'; end if;
  if not exists (select 1 from public.colis_staff where profile_id = v_who) then
    perform public.notif_send(v_who, 'equipe:' || v_company, 'Vous rejoignez l''équipe d''une compagnie', (select name from public.bus_companies where id = v_company), '/colis/coursier');
  end if;
  insert into public.colis_staff (profile_id, company_id, city, vehicle, plate) values (v_who, v_company, p_city, p_vehicle, upper(trim(p_plate)))
  on conflict (profile_id) do update set city = excluded.city, vehicle = excluded.vehicle, plate = excluded.plate;
end;
$$;
create or replace function public.colis_staff_active(p_profile uuid, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.colis_staff set active = coalesce(p_active, false) where profile_id = p_profile and company_id = public.bus_my_company();
  if not found then raise exception 'Personne introuvable dans votre équipe'; end if;
end;
$$;
create or replace function public.colis_staff_remove(p_profile uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.colis_legs where courier_id = p_profile and company_id = public.bus_my_company() and status in ('prise', 'recupere', 'retour')) then raise exception 'Ce coursier a encore des colis : attendez la fin de sa tournée'; end if;
  delete from public.colis_staff where profile_id = p_profile and company_id = public.bus_my_company();
  if not found then raise exception 'Personne introuvable dans votre équipe'; end if;
end;
$$;
-- L'équipe et son classement sur 30 jours. À l'heure : livré à domicile avant la fin du créneau de deux heures.
create or replace function public.colis_staff_list() returns table (id uuid, full_name text, phone text, city text, vehicle text, plate text, active boolean, problem text, open int, done int, failed int, slotted int, on_time int)
language sql stable security definer set search_path = public as $$
  select s.profile_id, p.full_name, p.phone, s.city, s.vehicle, s.plate, s.active, public.colis_staff_problem(s.profile_id),
    count(l.id) filter (where l.status in ('prise', 'recupere', 'retour'))::int, count(l.id) filter (where l.status = 'terminee' and l.updated_at > now() - interval '30 days')::int, count(l.id) filter (where l.status = 'echouee' and l.updated_at > now() - interval '30 days')::int,
    count(l.id) filter (where l.status = 'terminee' and l.kind = 'livraison' and l.slot_at is not null and l.updated_at > now() - interval '30 days')::int,
    count(l.id) filter (where l.status = 'terminee' and l.kind = 'livraison' and l.updated_at <= l.slot_at + interval '2 hours' and l.updated_at > now() - interval '30 days')::int
  from public.colis_staff s join public.profiles p on p.id = s.profile_id left join public.colis_legs l on l.courier_id = s.profile_id and l.company_id = s.company_id
  where s.company_id = public.colis_station() group by s.profile_id, p.full_name, p.phone, s.city, s.vehicle, s.plate, s.active order by 10 desc, 11, p.full_name
$$;
-- Où je suis salarié (pour l'espace coursier).
create or replace function public.colis_my_job() returns table (company text, phone text, city text, vehicle text, plate text, active boolean, problem text)
language sql stable security definer set search_path = public as $$
  select c.name, c.phone, s.city, s.vehicle, s.plate, s.active, public.colis_staff_problem(s.profile_id) from public.colis_staff s join public.bus_companies c on c.id = s.company_id where s.profile_id = auth.uid() $$;

-- Un trajet devient disponible : réservé à la compagnie si elle a un coursier salarié prêt dans la ville.
create or replace function public.colis_keep() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_company uuid; v_departs timestamptz;
begin
  if new.status <> 'disponible' then new.kept_until := null; return new; end if;
  if tg_op = 'UPDATE' and old.status = 'disponible' then return new; end if;
  select d.company_id, d.departs_at into v_company, v_departs from public.colis_parcels c join public.bus_departures d on d.id = c.departure_id where c.id = new.parcel_id;
  new.kept_until := case when exists (select 1 from public.colis_staff s where s.company_id = v_company and s.city = new.city and s.active and public.colis_staff_problem(s.profile_id) is null)
    then least(now() + interval '2 hours', new.slot_at - interval '3 hours', case when new.kind = 'collecte' then v_departs - interval '5 hours' end) end;
  if new.kept_until <= now() then new.kept_until := null; end if;
  return new;
end;
$$;
create trigger colis_keep before insert or update of status on public.colis_legs for each row execute function public.colis_keep();
-- Délai passé : proposé aux indépendants.
create or replace function public.colis_unkeep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in update public.colis_legs set kept_until = null where status = 'disponible' and kept_until <= now() returning id loop perform public.colis_offer(r.id); n := n + 1; end loop;
  return n;
end;
$$;

-- À mettre en tournée. Les montants ne sont montrés qu'au propriétaire et aux gestionnaires.
create or replace function public.colis_round_open() returns table (id uuid, ref text, kind text, mode text, city text, zone text, address text, slot_at timestamptz, departs_at timestamptz, trip text, weight_kg numeric, fragile boolean, kept_until timestamptz, net_fcfa int)
language sql stable security definer set search_path = public as $$
  select l.id, c.ref, l.kind, case when l.relay_id is null then 'domicile' else 'relais' end, l.city, l.zone, l.address, l.slot_at, d.departs_at, d.origin || ' → ' || d.destination, coalesce(c.verified_weight_kg, c.weight_kg), c.service in ('fragile', 'express_fragile'),
    case when l.kept_until > now() then l.kept_until end, case when public.bus_my_company() = d.company_id then public.colis_courier_net(l.fee_fcfa, l.relay_id is not null) end
  from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id join public.bus_departures d on d.id = c.departure_id
  where d.company_id = public.colis_station() and l.status = 'disponible' and (l.kind = 'livraison' or (d.status = 'programme' and d.departs_at > now() + interval '90 minutes')) and exists (select 1 from public.colis_staff s where s.company_id = d.company_id and s.city = l.city)
  order by coalesce(l.slot_at, d.departs_at), l.zone limit 100
$$;
create or replace function public.colis_round_assign(p_legs uuid[], p_courier uuid, p_day date) returns int
language plpgsql security definer set search_path = public as $$
declare v_company uuid := public.colis_station(); v_today date := (now() at time zone 'Africa/Abidjan')::date; s public.colis_staff; l public.colis_legs; c public.colis_parcels; d public.bus_departures; v_leg uuid; v_day date; v_kg numeric; v_cap int; v text; n int := 0;
begin
  if v_company is null then raise exception 'Réservé à l''équipe de la compagnie'; end if;
  select * into s from public.colis_staff where profile_id = p_courier and company_id = v_company;
  if s.profile_id is null then raise exception 'Personne introuvable dans votre équipe'; end if;
  if not s.active then raise exception 'Ce coursier est en congé'; end if;
  v := public.colis_staff_problem(p_courier);
  if v is not null then raise exception 'Ce coursier ne peut pas recevoir de tournée : %', v; end if;
  if coalesce(cardinality(p_legs), 0) not between 1 and 30 then raise exception 'Choisissez de 1 à 30 colis'; end if;
  perform pg_advisory_xact_lock(hashtext('coursier' || p_courier::text));
  v_cap := case s.vehicle when 'moto' then 25 else 500 end;
  foreach v_leg in array p_legs loop
    select * into l from public.colis_legs where id = v_leg for update;
    select * into c from public.colis_parcels where id = l.parcel_id; select * into d from public.bus_departures where id = c.departure_id;
    if l.id is null or d.company_id is distinct from v_company then raise exception 'Colis introuvable'; end if;
    if l.status <> 'disponible' then raise exception 'Colis % déjà confié à un coursier ou annulé', c.ref; end if;
    if l.city <> s.city then raise exception 'Colis % : ce coursier n''est pas à %', c.ref, l.city; end if;
    if c.sender_id = p_courier then raise exception 'Colis % : ce coursier en est l''expéditeur', c.ref; end if;
    if l.kind = 'collecte' and (d.status <> 'programme' or d.departs_at < now() + interval '90 minutes') then raise exception 'Colis % : trop tard pour ce départ', c.ref; end if;
    v_day := greatest(coalesce((l.slot_at at time zone 'Africa/Abidjan')::date, p_day, v_today), v_today);   -- le créneau choisi par le client décide du jour
    if v_day > v_today + 7 then raise exception 'Colis % : une tournée se prépare 7 jours à l''avance au plus', c.ref; end if;
    if l.kind = 'collecte' and v_day > (d.departs_at at time zone 'Africa/Abidjan')::date then raise exception 'Colis % : l''autocar part avant ce jour', c.ref; end if;
    select coalesce(sum(coalesce(x.verified_weight_kg, x.weight_kg)), 0) into v_kg from public.colis_legs y join public.colis_parcels x on x.id = y.parcel_id where y.courier_id = p_courier and y.company_id = v_company and y.round_day = v_day and y.kind = l.kind and y.status in ('prise', 'recupere', 'retour');
    if v_kg + coalesce(c.verified_weight_kg, c.weight_kg) > v_cap then raise exception 'Capacité dépassée : % kg déjà pris sur %', v_kg, v_cap; end if;
    if (select count(*) from public.colis_legs where courier_id = p_courier and company_id = v_company and round_day = v_day and status <> 'annulee') >= 30 then raise exception 'Trente colis par tournée au plus'; end if;
    update public.colis_legs set status = 'prise', courier_id = p_courier, company_id = v_company, round_day = v_day, updated_at = now(),
      round_pos = (select coalesce(max(round_pos), 0) + 1 from public.colis_legs where courier_id = p_courier and company_id = v_company and round_day = v_day) where id = v_leg;
    perform public.colis_unoffer(v_leg);
    perform public.notif_send(p_courier, 'tournee:' || v_day, 'Votre tournée du ' || to_char(v_day, 'DD/MM'), (select count(*) from public.colis_legs where courier_id = p_courier and company_id = v_company and round_day = v_day and status in ('prise', 'recupere', 'retour')) || ' colis', '/colis/coursier');
    perform public.notif_send(c.sender_id, 'coursier:' || v_leg, case l.kind when 'collecte' then 'Un coursier viendra chercher votre colis' else 'Un coursier va livrer votre colis' end, c.ref || coalesce(', créneau du ' || public.notif_at(l.slot_at), ''), '/colis');
    n := n + 1;
  end loop;
  return n;
end;
$$;
create or replace function public.colis_round_drop(p_leg uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_who uuid; v_ref text;
begin
  select l.courier_id, c.ref into v_who, v_ref from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id where l.id = p_leg and l.company_id = public.colis_station() and l.status = 'prise' for update of l;
  if not found then raise exception 'Colis introuvable, ou déjà entre les mains du coursier'; end if;
  update public.colis_legs set status = 'disponible', courier_id = null, company_id = null, round_day = null, round_pos = null, updated_at = now() where id = p_leg;
  perform public.colis_offer(p_leg);
  perform public.notif_send(v_who, 'mission:' || p_leg, 'Colis retiré de votre tournée', v_ref, '/colis/coursier');
end;
$$;
-- Ne pas attendre la fin du délai : proposer aux indépendants.
create or replace function public.colis_round_release(p_leg uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.colis_legs l set kept_until = null from public.colis_parcels c join public.bus_departures d on d.id = c.departure_id where l.id = p_leg and c.id = l.parcel_id and d.company_id = public.colis_station() and l.status = 'disponible' and l.kept_until > now();
  if not found then raise exception 'Ce colis est déjà proposé aux coursiers indépendants'; end if;
  perform public.colis_offer(p_leg);
end;
$$;
create or replace function public.colis_round_move(p_leg uuid, p_up boolean) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; o public.colis_legs;
begin
  select * into l from public.colis_legs where id = p_leg and company_id = public.colis_station() and status in ('prise', 'recupere', 'retour') for update;
  if l.id is null then raise exception 'Colis introuvable'; end if;
  select * into o from public.colis_legs where courier_id = l.courier_id and company_id = l.company_id and round_day = l.round_day and status in ('prise', 'recupere', 'retour') and case when p_up then round_pos < l.round_pos else round_pos > l.round_pos end
  order by case when p_up then -round_pos else round_pos end limit 1 for update;
  if o.id is null then return; end if;
  update public.colis_legs set round_pos = case id when l.id then o.round_pos else l.round_pos end where id in (l.id, o.id);
end;
$$;
create or replace function public.colis_round_sort(p_courier uuid, p_day date) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.colis_legs l set round_pos = x.n from (select id, row_number() over (order by slot_at nulls last, zone, round_pos) n from public.colis_legs where courier_id = p_courier and company_id = public.colis_station() and round_day = p_day) x where l.id = x.id;
  if not found then raise exception 'Tournée introuvable'; end if;
end;
$$;
-- Tournées d'un jour, avec les colis des jours passés encore entre les mains des coursiers.
create or replace function public.colis_round_list(p_day date) returns table (id uuid, courier_id uuid, ref text, kind text, mode text, status text, zone text, address text, contact_name text, contact_phone text, slot_at timestamptz, round_day date, weight_kg numeric, attempts int, last_failure text, done_at timestamptz)
language sql stable security definer set search_path = public as $$
  select l.id, l.courier_id, c.ref, l.kind, case when l.relay_id is null then 'domicile' else 'relais' end, l.status, l.zone, l.address, l.contact_name, l.contact_phone, l.slot_at, l.round_day, coalesce(c.verified_weight_kg, c.weight_kg), l.attempts, l.last_failure, case when l.status in ('terminee', 'echouee') then l.updated_at end
  from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id
  where l.company_id = public.colis_station() and l.status <> 'annulee' and (l.round_day = p_day or (l.round_day < p_day and l.status in ('prise', 'recupere', 'retour')))
  order by l.courier_id, l.round_day, l.round_pos limit 500
$$;

drop function public.colis_my_missions();
create function public.colis_my_missions()
returns table (id uuid, parcel_id uuid, ref text, kind text, mode text, status text, zone text, address text, landmark text, contact_name text, contact_phone text, slot_at timestamptz, weight_kg numeric, size colis_size, service colis_service,
               departs_at timestamptz, trip text, company text, station text, attempts int, last_failure text, net_fcfa int, arrival_state text, to_return boolean, round_day date, round_pos int)
language sql stable security definer set search_path = public as $$
  select l.id, c.id, c.ref, l.kind, case when l.relay_id is null then 'domicile' else 'relais' end, l.status, l.zone, l.address, l.landmark, l.contact_name, l.contact_phone, l.slot_at, coalesce(c.verified_weight_kg, c.weight_kg), c.size, c.service,
         d.departs_at, d.origin || ' → ' || d.destination, b.name, b.address, l.attempts, l.last_failure, case when l.company_id is null then public.colis_courier_net(l.fee_fcfa, l.relay_id is not null) end, c.arrival_state, l.status = 'annulee', l.round_day, l.round_pos
  from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id join public.bus_departures d on d.id = c.departure_id join public.bus_companies b on b.id = d.company_id
  where l.courier_id = auth.uid() and (l.status in ('prise', 'recupere', 'retour') or (l.status = 'annulee' and c.place = 'coursier' and c.holder_id = auth.uid()))
  order by l.round_day nulls last, l.round_pos, l.slot_at nulls last, l.created_at
$$;

-- Fonctions des lots précédents, corrigées sans être réécrites.
do $$
declare x record; d text; n text;
begin
  for x in select * from (values
    ('colis_offer', '  for r in select c.profile_id', E'  if l.kept_until > now() then                         -- la compagnie d''abord\n    for r in select b.owner_id as who from public.colis_parcels c join public.bus_departures d on d.id = c.departure_id join public.bus_companies b on b.id = d.company_id where c.id = l.parcel_id\n             union select s.profile_id from public.colis_parcels c join public.bus_departures d on d.id = c.departure_id join public.bus_staff s on s.company_id = d.company_id where c.id = l.parcel_id loop\n      perform public.notif_send(r.who, ''mission:'' || l.id, ''Colis à mettre en tournée'', l.zone || '', '' || l.city, ''/colis/tournees'');\n    end loop;\n    return;\n  end if;\n  for r in select c.profile_id'),
    ('colis_missions', 'l.status = ''disponible'' join', 'l.status = ''disponible'' and (l.kept_until is null or l.kept_until <= now()) join'),
    ('colis_take', '  select * into c from public.colis_parcels where id = l.parcel_id;', E'  if l.kept_until > now() then raise exception ''Mission réservée à la compagnie pour le moment''; end if;\n  select * into c from public.colis_parcels where id = l.parcel_id;'),
    ('colis_untake', 'begin' || chr(10), E'begin\n  if exists (select 1 from public.colis_legs where id = p_leg and courier_id = auth.uid() and company_id is not null) then raise exception ''Demandez à votre compagnie de retirer ce colis de votre tournée''; end if;\n'),
    ('colis_pay_courier', 'wallet_post(l.courier_id,', 'wallet_post(coalesce((select owner_id from public.bus_companies where id = l.company_id), l.courier_id),'),
    ('colis_cancel', 'wallet_post(l.courier_id,', 'wallet_post(coalesce((select owner_id from public.bus_companies where id = l.company_id), l.courier_id),'),
    ('colis_courier_stats', 'sum(l.courier_net_fcfa)', 'sum(l.courier_net_fcfa) filter (where l.company_id is null)'),
    ('sys_tick', '''maint_remind''', '''maint_remind'', ''colis_unkeep'', ''svc_sweep''')
  ) v(f, a, b) loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = x.f;
    n := replace(d, x.a, x.b);
    if n = d then raise exception 'Lot 28 : % n''a pas été corrigée', x.f; end if;
    execute n;
  end loop;
end $$;

-- ========================= DROITS =========================
alter table public.service_closures enable row level security;
alter table public.colis_staff enable row level security;
revoke all on public.service_closures, public.colis_staff from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname as name from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in (
    'svc_closed', 'svc_name', 'svc_guard', 'svc_tell', 'svc_close', 'svc_open', 'svc_sweep', 'bus_driver_problem', 'bus_driver_guard', 'bus_rate', 'bus_has_driver', 'bus_driver_figures', 'bus_my_driving', 'bus_driver_cards',
    'colis_station', 'colis_staff_problem', 'colis_staff_save', 'colis_staff_active', 'colis_staff_remove', 'colis_staff_list', 'colis_my_job', 'colis_keep', 'colis_unkeep', 'colis_round_open', 'colis_round_assign', 'colis_round_drop',
    'colis_round_release', 'colis_round_move', 'colis_round_sort', 'colis_round_list', 'colis_my_missions') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.name not in ('svc_name', 'svc_guard', 'svc_tell', 'svc_sweep', 'bus_driver_problem', 'bus_driver_guard', 'bus_driver_figures', 'colis_station', 'colis_staff_problem', 'colis_keep', 'colis_unkeep') then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.name = 'svc_closed' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
