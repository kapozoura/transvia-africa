-- Lot 15 — VTC complet et Espace Flotte : course programmée, arrêts, course pour un proche, objets perdus,
-- véhicules d'une flotte confiés à des chauffeurs, partage des gains, entretien, chiffres.
-- Hypothèses à valider : programmation de 45 min à 30 jours à l'avance ; annulation gratuite plus de 2 h avant, 500 FCFA ensuite ;
-- sans chauffeur 15 min avant l'heure ou chauffeur pas parti 15 min après : remboursement intégral ; objets perdus : 7 jours ;
-- le propriétaire fixe la part du chauffeur (0 à 100 % du net après commission de 8 %) et le chauffeur doit l'accepter.

-- ========================= STRUCTURE =========================
alter table public.vtc_vehicles add column paused boolean not null default false;
alter table public.vtc_rides
  add column scheduled_at timestamptz, add column launched boolean not null default true, add column reminded boolean not null default false,
  add column stops text[] not null default '{}', add column passenger_name text, add column passenger_phone text,
  add column fleet_id uuid references public.profiles(id), add column driver_share int check (driver_share between 0 and 100),
  add column fleet_net_fcfa int not null default 0, add column ended_at timestamptz;
grant select (scheduled_at, launched, stops, passenger_name, ended_at) on public.vtc_rides to authenticated;
-- Une course programmée ne bloque ni le passager ni le chauffeur avant le départ.
drop index public.vtc_one_active_passenger; drop index public.vtc_one_active_driver;
create unique index vtc_one_active_passenger on public.vtc_rides (passenger_id) where scheduled_at is null and status in ('demande','acceptee','arrivee','en_cours');
create unique index vtc_one_active_driver on public.vtc_rides (driver_id) where launched and status in ('acceptee','arrivee','en_cours');
create unique index vtc_one_driver_online on public.vtc_drivers (vehicle_id) where online;
create index vtc_rides_vehicle_idx on public.vtc_rides (vehicle_id, ended_at);

create table public.vtc_fleets (
  owner_id uuid primary key references public.profiles(id),
  name text not null,
  created_at timestamptz not null default now()
);
create table public.vtc_assignments (
  id uuid primary key default gen_random_uuid(),
  vehicle_id uuid not null references public.vtc_vehicles(id),
  driver_id uuid not null references public.profiles(id),
  driver_share int not null check (driver_share between 0 and 100),
  status text not null default 'proposee' check (status in ('proposee', 'active', 'refusee', 'terminee')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index vtc_assignments_live_idx on public.vtc_assignments (vehicle_id) where status in ('proposee', 'active');
create index vtc_assignments_driver_idx on public.vtc_assignments (driver_id);
create table public.vtc_maintenance (
  id uuid primary key default gen_random_uuid(),
  vehicle_id uuid not null references public.vtc_vehicles(id),
  kind text not null check (kind in ('entretien', 'vidange', 'pneus', 'freins', 'controle_technique', 'reparation', 'autre')),
  due_on date not null,
  done_on date,
  cost_fcfa int not null default 0 check (cost_fcfa between 0 and 50000000),
  note text,
  created_at timestamptz not null default now()
);
create index vtc_maintenance_idx on public.vtc_maintenance (vehicle_id, due_on);
create table public.vtc_drops (                     -- désistements du chauffeur
  id bigint generated always as identity primary key,
  ride_id uuid not null references public.vtc_rides(id),
  driver_id uuid not null references public.profiles(id),
  vehicle_id uuid references public.vtc_vehicles(id),
  created_at timestamptz not null default now()
);
create index vtc_drops_idx on public.vtc_drops (driver_id, created_at);
create table public.vtc_lost_items (
  id uuid primary key default gen_random_uuid(),
  ride_id uuid not null references public.vtc_rides(id),
  passenger_id uuid not null references public.profiles(id),
  driver_id uuid not null references public.profiles(id),
  description text not null,
  status text not null default 'declare' check (status in ('declare', 'retrouve', 'non_trouve', 'rendu')),
  answer text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index vtc_lost_items_idx on public.vtc_lost_items (ride_id);
alter table public.vtc_fleets enable row level security;
alter table public.vtc_assignments enable row level security;
alter table public.vtc_maintenance enable row level security;
alter table public.vtc_drops enable row level security;
alter table public.vtc_lost_items enable row level security;
revoke all on public.vtc_fleets, public.vtc_assignments, public.vtc_maintenance, public.vtc_drops, public.vtc_lost_items from anon, authenticated;
grant select on public.vtc_lost_items to authenticated;
create policy vtc_lost_select on public.vtc_lost_items for select to authenticated using (passenger_id = auth.uid() or driver_id = auth.uid() or public.is_staff());

-- ========================= TRAJET ET PRIX =========================
create or replace function public.vtc_trip_km(p_pickup text, p_dropoff text, p_stops text[]) returns numeric
language plpgsql stable security definer set search_path = public as $$
declare v_path text[] := array[p_pickup] || coalesce(p_stops, '{}') || array[p_dropoff]; v_km numeric := 0; i int;
begin
  if coalesce(cardinality(p_stops), 0) > 2 then raise exception 'Deux arrêts maximum'; end if;
  if p_pickup = p_dropoff then raise exception 'Départ et arrivée identiques'; end if;
  for i in 1 .. cardinality(v_path) loop
    if v_path[i] is null or not exists (select 1 from public.vtc_zones where name = v_path[i]) then raise exception 'Zone inconnue'; end if;
    if i > 1 then
      if v_path[i] = v_path[i - 1] then raise exception 'Deux étapes de suite dans le même quartier'; end if;
      v_km := v_km + public.vtc_km(v_path[i - 1], v_path[i]);
    end if;
  end loop;
  return v_km;
end;
$$;
create or replace function public.vtc_price_km(p_km numeric, p_cat vtc_category) returns int
language sql immutable set search_path = public as $$
  select greatest(1000, (round((600 + 250 * p_km) *
    case p_cat when 'eco' then 0.85 when 'standard' then 1 when 'confort' then 1.3 when 'premium' then 1.8
               when 'xl' then 1.6 else 1 end / 100) * 100)::int)
$$;
create or replace function public.vtc_price(p_a text, p_b text, p_cat vtc_category) returns int
language sql stable set search_path = public as $$ select public.vtc_price_km(public.vtc_km(p_a, p_b), p_cat) $$;
-- Durée prudente : 25 km/h, 5 min par arrêt, 10 min de prise en charge.
create or replace function public.vtc_minutes(p_km numeric, p_stops int) returns int
language sql immutable set search_path = public as $$ select ceil(p_km * 60 / 25)::int + 5 * p_stops + 10 $$;
create or replace function public.vtc_quote_trip(p_pickup text, p_dropoff text, p_stops text[] default '{}')
returns table (category vtc_category, price_fcfa int, distance_km numeric, minutes int)
language plpgsql stable security definer set search_path = public as $$
declare v_km numeric;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  v_km := public.vtc_trip_km(p_pickup, p_dropoff, p_stops);
  return query select c, public.vtc_price_km(v_km, c), v_km, public.vtc_minutes(v_km, coalesce(cardinality(p_stops), 0)) from unnest(enum_range(null::vtc_category)) c;
end;
$$;

-- ========================= RÈGLEMENT =========================
-- Véhicule d'une flotte : le net est partagé entre le chauffeur et le propriétaire.
create or replace function public.vtc_settle(p_ride uuid, p_refund int, p_status vtc_ride_status) returns void
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides; v_retained int; v_comm int := 0; v_net int := 0; v_fleet int := 0; v_label text;
begin
  select * into r from public.vtc_rides where id = p_ride for update;
  v_label := 'VTC ' || r.pickup || ' → ' || r.dropoff || ' (' || r.ref || ')';
  v_retained := r.price_fcfa - p_refund;
  if v_retained > 0 and r.driver_id is null then p_refund := r.price_fcfa; v_retained := 0; end if;   -- aucun chauffeur : tout est rendu
  if p_refund > 0 then
    perform public.wallet_post(r.passenger_id, p_refund, 'remboursement', 'Remboursement — ' || v_label, auth.uid());
  end if;
  if v_retained > 0 then
    v_comm := round(v_retained * 0.08);
    v_net := v_retained - v_comm;
    if r.fleet_id is not null then
      v_fleet := v_net - round(v_net * r.driver_share / 100.0)::int; v_net := v_net - v_fleet;
      if v_fleet > 0 then perform public.wallet_post(r.fleet_id, v_fleet, 'revenu', 'Flotte ' || v_label, auth.uid()); end if;
    end if;
    if v_net > 0 then perform public.wallet_post(r.driver_id, v_net, 'revenu', v_label, auth.uid()); end if;
  end if;
  update public.vtc_rides set status = p_status, refunded_fcfa = p_refund, driver_net_fcfa = v_net, fleet_net_fcfa = v_fleet,
         commission_fcfa = v_comm, ended_at = now(), updated_at = now() where id = p_ride;
end;
$$;

-- Reprise au propriétaire de sa part, quand l'équipe rembourse un passager.
create or replace function public.vtc_charge_fleet(p_ride uuid, p_amount int, p_label text) returns int
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides; v int;
begin
  select * into r from public.vtc_rides where id = p_ride for update;
  if r.fleet_id is null then return 0; end if;
  select greatest(least(p_amount, r.fleet_net_fcfa, balance_fcfa), 0)::int into v from public.wallets where profile_id = r.fleet_id for update;
  if coalesce(v, 0) = 0 then return 0; end if;
  perform public.wallet_post(r.fleet_id, -v, 'ajustement_equipe', p_label, auth.uid());
  update public.vtc_rides set fleet_net_fcfa = fleet_net_fcfa - v where id = p_ride;
  return v;
end;
$$;
-- sec_decide (lot 13) : la reprise est répartie entre le chauffeur et le propriétaire, selon ce que chacun a reçu.
do $$
declare v_def text := pg_get_functiondef('public.sec_decide(uuid, boolean, int, boolean, text)'::regprocedure);
  a text := 'select least(v_refund, v_net, balance_fcfa)::int into v_charge';
  b text := 'driver_net_fcfa = driver_net_fcfa - v_charge, updated_at = now() where id = r.id; end if;';
begin
  if strpos(v_def, a) = 0 or strpos(v_def, b) = 0 then raise exception 'sec_decide a changé : adapter le lot 15'; end if;
  v_def := replace(v_def, a, 'select least(case when r.fleet_id is null then v_refund else round(v_refund::numeric * v_net / greatest(v_net + r.fleet_net_fcfa, 1))::int end, v_net, balance_fcfa)::int into v_charge');
  v_def := replace(v_def, b, b || E'\n    if p_charge_driver and r.fleet_id is not null then v_charge := v_charge + public.vtc_charge_fleet(r.id, v_refund - v_charge, ''Signalement '' || i.ref || '' — '' || i.trip_label); end if;');
  execute v_def;
end $$;

-- ========================= QUI PEUT CONDUIRE QUOI =========================
-- Renvoie le motif du refus, ou null si ce chauffeur peut utiliser ce véhicule.
create or replace function public.vtc_drive_error(p_driver uuid, p_vehicle uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v public.vtc_vehicles;
begin
  if not exists (select 1 from public.profile_roles where profile_id = p_driver and status = 'actif' and role = 'chauffeur_vtc') then return 'Rôle Chauffeur VTC non activé'; end if;
  if not exists (select 1 from public.profiles where id = p_driver and status = 'actif') then return 'Compte bloqué'; end if;
  select * into v from public.vtc_vehicles where id = p_vehicle;
  if not found or not v.approved then return 'Choisissez un véhicule approuvé par Transvia'; end if;
  if v.owner_id <> p_driver then
    if not exists (select 1 from public.vtc_assignments where vehicle_id = p_vehicle and driver_id = p_driver and status = 'active') then return 'Choisissez un véhicule approuvé par Transvia'; end if;
    if not exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id where r.profile_id = v.owner_id and r.role = 'flotte_vtc' and r.status = 'actif' and p.status = 'actif') then
      return 'La flotte de ce véhicule est suspendue';
    end if;
  end if;
  if v.paused then return 'Ce véhicule est immobilisé par son propriétaire'; end if;
  return null;
end;
$$;
-- Une course du chauffeur ou du véhicule occupe-t-elle déjà ce créneau ?
create or replace function public.vtc_busy(p_driver uuid, p_vehicle uuid, p_from timestamptz, p_to timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.vtc_rides r where (r.driver_id = p_driver or r.vehicle_id = p_vehicle) and r.driver_id is not null and r.status in ('acceptee', 'arrivee', 'en_cours')
    and coalesce(r.scheduled_at, r.created_at) - interval '15 minutes' < p_to
    and coalesce(r.scheduled_at, r.created_at) + make_interval(mins => public.vtc_minutes(r.distance_km, cardinality(r.stops)) + 15) > p_from)
$$;

-- Papiers : ceux du chauffeur et ceux du propriétaire du véhicule.
create or replace function public.doc_activity_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_vehicle uuid; v_role text; v_bad text[];
begin
  if tg_table_name = 'vtc_drivers' then v_owner := new.profile_id; v_vehicle := new.vehicle_id; v_role := 'chauffeur_vtc';
  elsif tg_table_name = 'vtc_rides' then v_owner := new.driver_id; v_vehicle := new.vehicle_id; v_role := 'chauffeur_vtc';
  elsif tg_table_name = 'fret_missions' then v_owner := new.driver_id; v_vehicle := new.truck_id; v_role := 'chauffeur_fret';
  elsif tg_table_name = 'carpool_trips' then v_owner := new.driver_id; v_role := 'conducteur_covoiturage';
  elsif tg_table_name = 'bus_departures' then v_vehicle := new.vehicle_id; v_owner := public.doc_vehicle_owner(new.vehicle_id); v_role := 'compagnie';
  else v_owner := new.owner_id; v_vehicle := new.vehicle_id;
  end if;
  v_bad := coalesce(case when v_role is not null then public.doc_blocked(v_owner, 'role', v_role) end, '{}')
        || coalesce(case when v_vehicle is not null then public.doc_blocked(public.doc_vehicle_owner(v_vehicle), 'vehicule', v_vehicle::text) end, '{}');
  if cardinality(v_bad) > 0 then
    if tg_table_name = 'rental_bookings' then raise exception 'Véhicule indisponible'; end if;
    raise exception 'Document expiré ou refusé : %. Renouvelez-le pour continuer', array_to_string(v_bad, ', ');
  end if;
  return new;
end;
$$;

create or replace function public.vtc_set_online(p_online boolean, p_vehicle uuid, p_zone text) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_err text;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if p_online then
    v_err := public.vtc_drive_error(v_uid, p_vehicle);
    if v_err is not null then raise exception '%', v_err; end if;
    if not exists (select 1 from public.vtc_zones where name = p_zone) then raise exception 'Zone inconnue'; end if;
    if exists (select 1 from public.vtc_drivers where vehicle_id = p_vehicle and online and profile_id <> v_uid) then raise exception 'Une autre personne est déjà en ligne avec ce véhicule'; end if;
  elsif exists (select 1 from public.vtc_rides where driver_id = v_uid and launched and status in ('acceptee','arrivee','en_cours')) then
    raise exception 'Terminez votre course en cours avant de passer hors ligne';
  end if;
  insert into public.vtc_drivers (profile_id, vehicle_id, online, zone, updated_at)
  values (v_uid, case when p_online then p_vehicle end, coalesce(p_online, false), case when p_online then p_zone end, now())
  on conflict (profile_id) do update set vehicle_id = excluded.vehicle_id, online = excluded.online, zone = excluded.zone, updated_at = now();
end;
$$;

-- ========================= PASSAGER =========================
create or replace function public.vtc_book(p_pickup text, p_dropoff text, p_category vtc_category, p_stops text[] default '{}', p_at timestamptz default null,
  p_name text default null, p_phone text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_price int; v_km numeric; v_ref text; v_id uuid; v_bal bigint; v_stops text[] := coalesce(p_stops, '{}');
  v_name text := nullif(trim(coalesce(p_name, '')), ''); v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '[ .-]', '', 'g'), '');
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if p_category is null then raise exception 'Choisissez une catégorie'; end if;
  v_km := public.vtc_trip_km(p_pickup, p_dropoff, v_stops);
  if p_at is not null and p_at < now() + interval '45 minutes' then raise exception 'Une course programmée se réserve au moins 45 minutes à l''avance : choisissez « Maintenant »'; end if;
  if p_at > now() + interval '30 days' then raise exception 'Réservation possible jusqu''à 30 jours à l''avance'; end if;
  if v_name is not null or v_phone is not null then
    if length(coalesce(v_name, '')) not between 2 and 60 then raise exception 'Indiquez le nom de la personne transportée'; end if;
    if coalesce(v_phone, '') !~ '^\+?[0-9]{8,15}$' then raise exception 'Numéro de téléphone de la personne invalide'; end if;
  end if;
  perform public.vtc_sweep();
  if p_at is null and exists (select 1 from public.vtc_rides where passenger_id = v_uid and scheduled_at is null and status in ('demande','acceptee','arrivee','en_cours')) then
    raise exception 'Vous avez déjà une course en cours';
  end if;
  if p_at is not null and (select count(*) from public.vtc_rides where passenger_id = v_uid and scheduled_at is not null and status in ('demande','acceptee')) >= 10 then
    raise exception 'Dix courses programmées maximum';
  end if;
  v_price := public.vtc_price_km(v_km, p_category);
  select balance_fcfa into v_bal from public.wallets where profile_id = v_uid;
  if v_bal is null or v_bal < v_price then raise exception 'Solde Wallet insuffisant : il faut % FCFA', v_price; end if;
  v_ref := 'TVV-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
  perform public.wallet_post(v_uid, -v_price, 'paiement', 'VTC ' || p_pickup || ' → ' || p_dropoff || ' (' || v_ref || ')', v_uid);
  insert into public.vtc_rides (ref, passenger_id, category, pickup, dropoff, distance_km, price_fcfa, pin, stops, scheduled_at, launched, passenger_name, passenger_phone)
  values (v_ref, v_uid, p_category, p_pickup, p_dropoff, v_km, v_price, lpad((floor(random() * 10000))::int::text, 4, '0'), v_stops, p_at, p_at is null, v_name, v_phone) returning id into v_id;
  return v_id;
end;
$$;
create or replace function public.vtc_request(p_pickup text, p_dropoff text, p_category vtc_category) returns uuid
language sql security definer set search_path = public as $$ select public.vtc_book(p_pickup, p_dropoff, p_category) $$;

-- Frais d'annulation du passager, à l'instant présent.
create or replace function public.vtc_cancel_fee(p_ride uuid) returns int
language sql stable security definer set search_path = public as $$
  select case when status = 'demande' then 0 when status = 'arrivee' then 1000 when not launched and scheduled_at > now() + interval '2 hours' then 0 else 500 end
  from public.vtc_rides where id = p_ride and passenger_id = auth.uid() and status in ('demande', 'acceptee', 'arrivee')
$$;
create or replace function public.vtc_cancel_ride(p_ride uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides; v_refund int;
begin
  select * into r from public.vtc_rides where id = p_ride for update;
  if not found or r.passenger_id is distinct from auth.uid() then raise exception 'Course introuvable'; end if;
  if r.status not in ('demande','acceptee','arrivee') then raise exception 'Cette course ne peut plus être annulée'; end if;
  v_refund := r.price_fcfa - public.vtc_cancel_fee(p_ride);
  perform public.vtc_settle(p_ride, v_refund, 'annulee_passager');
  return v_refund;
end;
$$;

-- Ce que le passager et le chauffeur voient l'un de l'autre. Le téléphone du proche n'est lisible que pendant la course.
create or replace function public.vtc_ride_card(p_ride uuid)
returns table (driver_name text, driver_stars numeric, driver_ratings int, vehicle text, traveller text, phone text)
language sql stable security definer set search_path = public as $$
  select nullif(split_part(d.full_name, ' ', 1), ''), s.a, s.c, v.model || ' — ' || v.plate, coalesce(r.passenger_name, nullif(split_part(p.full_name, ' ', 1), '')),
         case when r.passenger_id = auth.uid() or r.status in ('acceptee', 'arrivee', 'en_cours') then r.passenger_phone end
  from public.vtc_rides r join public.profiles p on p.id = r.passenger_id
  left join public.profiles d on d.id = r.driver_id left join public.vtc_vehicles v on v.id = r.vehicle_id and r.driver_id is not null
  cross join lateral (select round(avg(x.rating), 1) a, count(x.rating)::int c from public.vtc_rides x where x.driver_id = r.driver_id) s
  where r.id = p_ride and auth.uid() in (r.passenger_id, r.driver_id)
$$;

-- ========================= CHAUFFEUR =========================
-- Prise d'une course : véhicule, papiers (déclencheur), créneau libre, part du chauffeur figée.
create or replace function public.vtc_take(p_ride uuid, p_vehicle uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.vtc_rides; v public.vtc_vehicles; v_err text; v_from timestamptz; v_share int;
begin
  perform pg_advisory_xact_lock(hashtext('vtc' || v_uid::text)); perform pg_advisory_xact_lock(hashtext('vtc' || p_vehicle::text));
  select * into r from public.vtc_rides where id = p_ride for update;
  if not found or r.status <> 'demande' then raise exception 'Course déjà prise ou annulée'; end if;
  if r.passenger_id = v_uid then raise exception 'Vous ne pouvez pas prendre votre propre course'; end if;
  v_err := public.vtc_drive_error(v_uid, p_vehicle);
  if v_err is not null then raise exception '%', v_err; end if;
  select * into v from public.vtc_vehicles where id = p_vehicle;
  if r.category <> v.category then raise exception 'Catégorie incompatible avec votre véhicule'; end if;
  if r.scheduled_at is null and exists (select 1 from public.vtc_rides where driver_id = v_uid and launched and status in ('acceptee','arrivee','en_cours')) then raise exception 'Vous avez déjà une course en cours'; end if;
  v_from := coalesce(r.scheduled_at, now());
  if public.vtc_busy(v_uid, p_vehicle, v_from, v_from + make_interval(mins => public.vtc_minutes(r.distance_km, cardinality(r.stops)))) then
    raise exception 'Une autre course vous occupe sur ce créneau, vous ou ce véhicule';
  end if;
  if v.owner_id <> v_uid then select driver_share into v_share from public.vtc_assignments where vehicle_id = p_vehicle and driver_id = v_uid and status = 'active'; end if;
  update public.vtc_rides set driver_id = v_uid, vehicle_id = p_vehicle, status = 'acceptee', fleet_id = case when v.owner_id <> v_uid then v.owner_id end, driver_share = v_share, updated_at = now() where id = p_ride;
end;
$$;
create or replace function public.vtc_accept(p_ride uuid) returns void
language plpgsql security definer set search_path = public as $$
declare d public.vtc_drivers;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into d from public.vtc_drivers where profile_id = auth.uid();
  if not found or not d.online or d.vehicle_id is null then raise exception 'Passez en ligne avec un véhicule approuvé'; end if;
  if exists (select 1 from public.vtc_rides where id = p_ride and scheduled_at is not null) then raise exception 'Course programmée : choisissez-la dans la liste des courses programmées'; end if;
  perform public.vtc_take(p_ride, d.vehicle_id);
end;
$$;
create or replace function public.vtc_accept_scheduled(p_ride uuid, p_vehicle uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  perform public.vtc_sweep();
  if not exists (select 1 from public.vtc_rides where id = p_ride and scheduled_at is not null) then raise exception 'Course introuvable'; end if;
  perform public.vtc_take(p_ride, p_vehicle);
end;
$$;

drop function public.vtc_open_requests();
create function public.vtc_open_requests()
returns table (id uuid, ref text, category vtc_category, pickup text, dropoff text, distance_km numeric, price_fcfa int, created_at timestamptz, stops text[], net_fcfa int)
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  perform public.vtc_sweep();
  return query
  select r.id, r.ref, r.category, r.pickup, r.dropoff, r.distance_km, r.price_fcfa, r.created_at, r.stops,
         round((r.price_fcfa - round(r.price_fcfa * 0.08)) * coalesce(a.driver_share, 100) / 100.0)::int
  from public.vtc_rides r
  join public.vtc_drivers d on d.profile_id = auth.uid() and d.online
  join public.vtc_vehicles v on v.id = d.vehicle_id and v.approved
  left join public.vtc_assignments a on a.vehicle_id = v.id and a.driver_id = auth.uid() and a.status = 'active' and v.owner_id <> auth.uid()
  where r.status = 'demande' and r.scheduled_at is null and r.category = v.category and r.passenger_id <> auth.uid()
  order by (r.pickup = d.zone) desc, r.created_at
  limit 20;
end;
$$;
-- Courses programmées à prendre, pour chaque véhicule utilisable ; pas besoin d'être en ligne.
create or replace function public.vtc_open_scheduled()
returns table (id uuid, vehicle_id uuid, plate text, category vtc_category, pickup text, dropoff text, stops text[], scheduled_at timestamptz, distance_km numeric, net_fcfa int)
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  perform public.vtc_sweep();
  return query
  select r.id, v.id, v.plate, r.category, r.pickup, r.dropoff, r.stops, r.scheduled_at, r.distance_km,
         round((r.price_fcfa - round(r.price_fcfa * 0.08)) * coalesce(a.driver_share, 100) / 100.0)::int
  from public.vtc_vehicles v
  left join public.vtc_assignments a on a.vehicle_id = v.id and a.driver_id = auth.uid() and a.status = 'active' and v.owner_id <> auth.uid()
  join public.vtc_rides r on r.category = v.category and r.status = 'demande' and r.scheduled_at is not null and r.passenger_id <> auth.uid()
  where (v.owner_id = auth.uid() or a.id is not null) and public.vtc_drive_error(auth.uid(), v.id) is null
    and not public.vtc_busy(auth.uid(), v.id, r.scheduled_at, r.scheduled_at + make_interval(mins => public.vtc_minutes(r.distance_km, cardinality(r.stops))))
  order by r.scheduled_at limit 40;
end;
$$;
-- Le chauffeur part vers le passager d'une course programmée : au plus tôt 90 min avant l'heure.
create or replace function public.vtc_launch(p_ride uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides;
begin
  select * into r from public.vtc_rides where id = p_ride and driver_id = auth.uid() for update;
  if not found or r.status <> 'acceptee' or r.launched then raise exception 'Course introuvable ou déjà commencée'; end if;
  if r.scheduled_at > now() + interval '90 minutes' then raise exception 'Trop tôt : le départ s''ouvre 90 minutes avant l''heure prévue'; end if;
  update public.vtc_rides set launched = true, updated_at = now() where id = p_ride;
exception when unique_violation then raise exception 'Terminez d''abord votre course en cours';
end;
$$;
create or replace function public.vtc_arrive(p_ride uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.vtc_rides set status = 'arrivee', updated_at = now()
  where id = p_ride and driver_id = auth.uid() and status = 'acceptee' and launched;
  if not found then raise exception 'Course introuvable ou pas à cette étape'; end if;
end;
$$;
-- Le chauffeur se désiste. Course programmée assez lointaine : proposée à d'autres ; sinon remboursement intégral. Vrai si remise en vente.
create or replace function public.vtc_release(p_ride uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides;
begin
  select * into r from public.vtc_rides where id = p_ride for update;
  if r.status = 'acceptee' then insert into public.vtc_drops (ride_id, driver_id, vehicle_id) values (r.id, r.driver_id, r.vehicle_id); end if;
  if not r.launched and r.scheduled_at > now() + interval '45 minutes' then
    update public.vtc_rides set status = 'demande', driver_id = null, vehicle_id = null, fleet_id = null, driver_share = null, reminded = false, updated_at = now() where id = p_ride;
    return true;
  end if;
  update public.vtc_rides set driver_id = null, fleet_id = null, driver_share = null where id = p_ride;
  perform public.vtc_settle(p_ride, r.price_fcfa, 'annulee_chauffeur');
  return false;
end;
$$;
drop function public.vtc_driver_cancel(uuid);
create function public.vtc_driver_cancel(p_ride uuid) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.vtc_rides where id = p_ride and driver_id = auth.uid() and status in ('acceptee','arrivee')) then raise exception 'Course introuvable ou ne peut plus être annulée'; end if;
  return public.vtc_release(p_ride);
end;
$$;

-- Demandes sans chauffeur, chauffeur pas parti, rappel au chauffeur une heure avant.
create or replace function public.vtc_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  for r in select id, price_fcfa from public.vtc_rides where status = 'demande' and coalesce(scheduled_at - interval '15 minutes', created_at + interval '10 minutes') < now() for update skip locked loop
    perform public.vtc_settle(r.id, r.price_fcfa, 'expiree');
    n := n + 1;
  end loop;
  for r in select id, driver_id, pickup, dropoff from public.vtc_rides where status = 'acceptee' and not launched and scheduled_at + interval '15 minutes' < now() for update skip locked loop
    perform public.vtc_release(r.id);
    perform public.notif_send(r.driver_id, 'vtc:' || r.id, 'Course programmée perdue', r.pickup || ' → ' || r.dropoff || ' : vous n''êtes pas parti à l''heure, le passager est remboursé', '/vtc/chauffeur', true);
    n := n + 1;
  end loop;
  for r in update public.vtc_rides set reminded = true where status = 'acceptee' and not launched and not reminded and scheduled_at < now() + interval '1 hour' returning id, driver_id, pickup, scheduled_at loop
    perform public.notif_send(r.driver_id, 'rappel-vtc:' || r.id, 'Course programmée bientôt', 'Départ de ' || r.pickup || ' le ' || public.notif_at(r.scheduled_at) || '. Appuyez sur « Je pars » en prenant la route', '/vtc/chauffeur', true);
  end loop;
  return n;
end;
$$;

-- Mes gains : aujourd'hui, 7 jours, 30 jours, total (heure d'Abidjan).
create or replace function public.vtc_driver_stats() returns table (period text, rides int, net_fcfa bigint, drops int)
language sql stable security definer set search_path = public as $$
  select x.p, (select count(*)::int from public.vtc_rides r where r.driver_id = auth.uid() and r.status = 'terminee' and coalesce(r.ended_at, r.updated_at) >= x.since),
         (select coalesce(sum(r.driver_net_fcfa), 0) from public.vtc_rides r where r.driver_id = auth.uid() and coalesce(r.ended_at, r.updated_at) >= x.since),
         (select count(*)::int from public.vtc_drops d where d.driver_id = auth.uid() and d.created_at >= x.since)
  from (values (1, 'Aujourd''hui', date_trunc('day', now() at time zone 'Africa/Abidjan') at time zone 'Africa/Abidjan'), (2, '7 jours', now() - interval '7 days'),
               (3, '30 jours', now() - interval '30 days'), (4, 'Total', '-infinity'::timestamptz)) x(o, p, since) order by x.o
$$;
-- Où sont les clients : demandes en attente et courses des 7 derniers jours par quartier de départ.
create or replace function public.vtc_demand() returns table (zone text, waiting int, week int)
language sql stable security definer set search_path = public as $$
  select z.name, count(*) filter (where r.status = 'demande')::int, count(r.id)::int
  from public.vtc_zones z left join public.vtc_rides r on r.pickup = z.name and r.created_at > now() - interval '7 days'
  where exists (select 1 from public.profile_roles where profile_id = auth.uid() and role in ('chauffeur_vtc', 'flotte_vtc') and status = 'actif')
  group by z.name order by 2 desc, 3 desc, 1
$$;
-- Véhicules que je peux conduire : les miens et ceux qu'une flotte me confie ou me propose.
create or replace function public.vtc_my_vehicles()
returns table (id uuid, plate text, model text, category vtc_category, approved boolean, paused boolean, mine boolean, assignment_id uuid, assignment_status text, driver_share int, fleet text, problem text)
language sql stable security definer set search_path = public as $$
  select v.id, v.plate, v.model, v.category, v.approved, v.paused, v.owner_id = auth.uid(), a.id, a.status, a.driver_share,
         case when v.owner_id <> auth.uid() then coalesce(f.name, o.full_name) end, public.vtc_drive_error(auth.uid(), v.id)
  from public.vtc_vehicles v join public.profiles o on o.id = v.owner_id left join public.vtc_fleets f on f.owner_id = v.owner_id
  left join public.vtc_assignments a on a.vehicle_id = v.id and a.driver_id = auth.uid() and a.status in ('proposee', 'active')
  where v.owner_id = auth.uid() or a.id is not null order by v.created_at
$$;

-- ========================= OBJETS PERDUS =========================
create or replace function public.vtc_lost_declare(p_ride uuid, p_description text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides; v_id uuid;
begin
  select * into r from public.vtc_rides where id = p_ride and passenger_id = auth.uid() for update;
  if not found or r.status <> 'terminee' or r.driver_id is null then raise exception 'Course introuvable ou pas terminée'; end if;
  if coalesce(r.ended_at, r.updated_at) < now() - interval '7 days' then raise exception 'La déclaration est possible pendant 7 jours après la course'; end if;
  if length(trim(coalesce(p_description, ''))) not between 5 and 300 then raise exception 'Décrivez l''objet en 5 à 300 caractères'; end if;
  if (select count(*) from public.vtc_lost_items where ride_id = p_ride) >= 3 then raise exception 'Trois objets maximum par course'; end if;
  insert into public.vtc_lost_items (ride_id, passenger_id, driver_id, description) values (p_ride, r.passenger_id, r.driver_id, trim(p_description)) returning id into v_id;
  perform public.notif_send(r.driver_id, 'objet:' || v_id, 'Objet oublié dans votre véhicule ?', trim(p_description), '/vtc/chauffeur');
end;
$$;
create or replace function public.vtc_lost_answer(p_id uuid, p_found boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare i public.vtc_lost_items; v_note text := nullif(left(trim(coalesce(p_note, '')), 300), '');
begin
  select * into i from public.vtc_lost_items where id = p_id and driver_id = auth.uid() for update;
  if not found or i.status not in ('declare', 'non_trouve') then raise exception 'Objet introuvable ou déjà traité'; end if;
  if p_found is null then raise exception 'Répondez par trouvé ou pas trouvé'; end if;
  if p_found and v_note is null then raise exception 'Indiquez où et quand le passager peut récupérer son objet'; end if;
  update public.vtc_lost_items set status = case when p_found then 'retrouve' else 'non_trouve' end, answer = v_note, updated_at = now() where id = p_id;
  perform public.notif_send(i.passenger_id, 'objet:' || p_id, case when p_found then 'Votre objet est retrouvé' else 'Le chauffeur n''a pas trouvé votre objet' end, i.description || coalesce('. ' || v_note, ''), '/vtc');
end;
$$;
create or replace function public.vtc_lost_returned(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare i public.vtc_lost_items;
begin
  update public.vtc_lost_items set status = 'rendu', updated_at = now() where id = p_id and passenger_id = auth.uid() and status <> 'rendu' returning * into i;
  if not found then raise exception 'Objet introuvable ou déjà rendu'; end if;
  perform public.notif_send(i.driver_id, 'objet:' || p_id, 'Objet rendu, merci', i.description, '/vtc/chauffeur');
end;
$$;

-- ========================= FLOTTE =========================
create or replace function public.vtc_fleet_check(p_vehicle uuid default null) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id where r.profile_id = auth.uid() and r.role = 'flotte_vtc' and r.status = 'actif' and p.status = 'actif') then
    raise exception 'Rôle Entrepreneur de flotte VTC non activé : demandez-le depuis Mon compte';
  end if;
  if p_vehicle is not null and not exists (select 1 from public.vtc_vehicles where id = p_vehicle and owner_id = auth.uid()) then raise exception 'Véhicule introuvable dans votre flotte'; end if;
end;
$$;
create or replace function public.vtc_fleet_save(p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.vtc_fleet_check();
  if length(trim(coalesce(p_name, ''))) not between 2 and 60 then raise exception 'Nom de la flotte : 2 à 60 caractères'; end if;
  insert into public.vtc_fleets (owner_id, name) values (auth.uid(), trim(p_name)) on conflict (owner_id) do update set name = excluded.name;
end;
$$;
create or replace function public.vtc_fleet_name() returns text
language sql stable security definer set search_path = public as $$ select name from public.vtc_fleets where owner_id = auth.uid() $$;
create or replace function public.vtc_assign(p_vehicle uuid, p_email text, p_share int) returns void
language plpgsql security definer set search_path = public as $$
declare v_who uuid; v_id uuid;
begin
  perform public.vtc_fleet_check(p_vehicle);
  if p_share is null or p_share not between 0 and 100 then raise exception 'Part du chauffeur : 0 à 100 %%'; end if;
  if not exists (select 1 from public.vtc_fleets where owner_id = auth.uid()) then raise exception 'Donnez d''abord un nom à votre flotte'; end if;
  select id into v_who from auth.users where lower(email) = lower(trim(p_email));
  if v_who = auth.uid() then raise exception 'Votre propre véhicule : passez en ligne depuis l''espace chauffeur, sans affectation'; end if;
  if v_who is null or not exists (select 1 from public.profile_roles where profile_id = v_who and role = 'chauffeur_vtc' and status = 'actif') then
    raise exception 'Aucun chauffeur VTC validé avec cet e-mail : la personne doit s''inscrire et obtenir le rôle Chauffeur VTC';
  end if;
  insert into public.vtc_assignments (vehicle_id, driver_id, driver_share) values (p_vehicle, v_who, p_share) returning id into v_id;
  perform public.notif_send(v_who, 'affectation:' || v_id, 'Une flotte vous propose un véhicule', (select f.name || ' : ' || v.model || ' ' || v.plate || ', votre part ' || p_share || ' %' from public.vtc_vehicles v join public.vtc_fleets f on f.owner_id = v.owner_id where v.id = p_vehicle), '/vtc/chauffeur');
exception when unique_violation then raise exception 'Ce véhicule a déjà un chauffeur ou une proposition en attente : retirez-la d''abord';
end;
$$;
create or replace function public.vtc_assignment_answer(p_id uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = public as $$
declare a public.vtc_assignments;
begin
  update public.vtc_assignments set status = case when p_accept then 'active' else 'refusee' end, updated_at = now() where id = p_id and driver_id = auth.uid() and status = 'proposee' returning * into a;
  if not found then raise exception 'Proposition introuvable ou déjà traitée'; end if;
  perform public.notif_send((select owner_id from public.vtc_vehicles where id = a.vehicle_id), 'affectation:' || a.id, case when p_accept then 'Chauffeur affecté' else 'Proposition refusée' end,
    (select p.full_name || ' : ' || v.model || ' ' || v.plate from public.profiles p, public.vtc_vehicles v where p.id = a.driver_id and v.id = a.vehicle_id), '/vtc/flotte');
end;
$$;
-- Libère un véhicule : chauffeur hors ligne, courses programmées confiées à d'autres. Refusé pendant une course.
create or replace function public.vtc_free_vehicle(p_vehicle uuid, p_driver uuid default null) returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  perform pg_advisory_xact_lock(hashtext('vtc' || p_vehicle::text));
  if exists (select 1 from public.vtc_rides where vehicle_id = p_vehicle and driver_id = coalesce(p_driver, driver_id) and launched and status in ('acceptee', 'arrivee', 'en_cours')) then
    raise exception 'Une course est en cours avec ce véhicule : attendez qu''elle se termine';
  end if;
  for r in select id, driver_id, pickup, dropoff, scheduled_at from public.vtc_rides where vehicle_id = p_vehicle and driver_id = coalesce(p_driver, driver_id) and not launched and status = 'acceptee' loop
    perform public.vtc_release(r.id);
    delete from public.vtc_drops where ride_id = r.id and driver_id = r.driver_id and r.driver_id <> auth.uid();   -- décision du propriétaire : pas un désistement du chauffeur
    perform public.notif_send(r.driver_id, 'vtc:' || r.id, 'Course programmée retirée', r.pickup || ' → ' || r.dropoff || ', ' || public.notif_at(r.scheduled_at) || ' : le véhicule n''est plus disponible', '/vtc/chauffeur');
    n := n + 1;
  end loop;
  update public.vtc_drivers set online = false, updated_at = now() where vehicle_id = p_vehicle and profile_id = coalesce(p_driver, profile_id) and online;
  return n;
end;
$$;
create or replace function public.vtc_assignment_end(p_id uuid) returns int
language plpgsql security definer set search_path = public as $$
declare a public.vtc_assignments; v_owner uuid; n int;
begin
  select x.* into a from public.vtc_assignments x where x.id = p_id for update;
  select owner_id into v_owner from public.vtc_vehicles where id = a.vehicle_id;
  if a.id is null or auth.uid() is null or auth.uid() not in (a.driver_id, v_owner) or a.status not in ('proposee', 'active') then raise exception 'Affectation introuvable ou déjà terminée'; end if;
  n := public.vtc_free_vehicle(a.vehicle_id, a.driver_id);
  update public.vtc_assignments set status = 'terminee', updated_at = now() where id = p_id;
  perform public.notif_send(case when auth.uid() = v_owner then a.driver_id else v_owner end, 'affectation:' || a.id, 'Fin d''affectation', (select model || ' ' || plate from public.vtc_vehicles where id = a.vehicle_id),
    case when auth.uid() = v_owner then '/vtc/chauffeur' else '/vtc/flotte' end);
  return n;
end;
$$;
create or replace function public.vtc_set_paused(p_vehicle uuid, p_paused boolean) returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  if p_paused is null or not exists (select 1 from public.vtc_vehicles where id = p_vehicle and owner_id = auth.uid()) then raise exception 'Véhicule introuvable'; end if;
  if p_paused then n := public.vtc_free_vehicle(p_vehicle); end if;
  update public.vtc_vehicles set paused = p_paused where id = p_vehicle;
  return n;
end;
$$;

create or replace function public.vtc_maint_add(p_vehicle uuid, p_kind text, p_due date, p_cost int, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.vtc_fleet_check(p_vehicle);
  if p_kind is null or p_kind not in ('entretien', 'vidange', 'pneus', 'freins', 'controle_technique', 'reparation', 'autre') then raise exception 'Choisissez un type d''entretien'; end if;
  if p_due is null or p_due not between current_date - 365 and current_date + 730 then raise exception 'Date d''entretien invalide'; end if;
  if coalesce(p_cost, 0) not between 0 and 50000000 then raise exception 'Coût invalide'; end if;
  insert into public.vtc_maintenance (vehicle_id, kind, due_on, cost_fcfa, note) values (p_vehicle, p_kind, p_due, coalesce(p_cost, 0), nullif(left(trim(coalesce(p_note, '')), 200), ''));
end;
$$;
create or replace function public.vtc_maint_done(p_id uuid, p_done date, p_cost int) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.vtc_fleet_check((select vehicle_id from public.vtc_maintenance where id = p_id));
  if p_done is null or p_done > current_date or p_done < current_date - 365 then raise exception 'Date de réalisation invalide'; end if;
  if p_cost is null or p_cost not between 0 and 50000000 then raise exception 'Coût invalide'; end if;
  update public.vtc_maintenance m set done_on = p_done, cost_fcfa = p_cost from public.vtc_vehicles v where m.id = p_id and v.id = m.vehicle_id and v.owner_id = auth.uid() and m.done_on is null;
  if not found then raise exception 'Entretien introuvable ou déjà effectué'; end if;
end;
$$;
create or replace function public.vtc_maint_delete(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from public.vtc_maintenance m using public.vtc_vehicles v where m.id = p_id and v.id = m.vehicle_id and v.owner_id = auth.uid();
  if not found then raise exception 'Entretien introuvable'; end if;
end;
$$;
create or replace function public.vtc_maint_list() returns table (id uuid, vehicle_id uuid, plate text, kind text, due_on date, done_on date, cost_fcfa int, note text)
language sql stable security definer set search_path = public as $$
  select m.id, m.vehicle_id, v.plate, m.kind, m.due_on, m.done_on, m.cost_fcfa, m.note from public.vtc_maintenance m join public.vtc_vehicles v on v.id = m.vehicle_id
  where v.owner_id = auth.uid() order by m.done_on is not null, case when m.done_on is null then m.due_on end, m.done_on desc limit 100
$$;

-- Chiffres d'une période (bornes incluses, jours d'Abidjan). Encaissé = prix moins remboursement.
create or replace function public.vtc_fleet_vehicles(p_from date, p_to date)
returns table (id uuid, plate text, model text, category vtc_category, approved boolean, paused boolean, online boolean, assignment_id uuid, assignment_status text, driver_name text, driver_share int,
               rides int, gross_fcfa bigint, commission_fcfa bigint, drivers_fcfa bigint, owner_fcfa bigint, maintenance_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select v.id, v.plate, v.model, v.category, v.approved, v.paused, exists (select 1 from public.vtc_drivers d where d.vehicle_id = v.id and d.online), a.id, a.status, p.full_name, a.driver_share,
         s.n, s.gross, s.comm, s.drv, s.own, (select coalesce(sum(m.cost_fcfa), 0) from public.vtc_maintenance m where m.vehicle_id = v.id and m.done_on between p_from and p_to)
  from public.vtc_vehicles v
  left join public.vtc_assignments a on a.vehicle_id = v.id and a.status in ('proposee', 'active') left join public.profiles p on p.id = a.driver_id
  cross join lateral (select count(*) filter (where r.status = 'terminee')::int n, coalesce(sum(r.price_fcfa - r.refunded_fcfa), 0) gross, coalesce(sum(r.commission_fcfa), 0) comm,
      coalesce(sum(r.driver_net_fcfa) filter (where r.fleet_id is not null), 0) drv, coalesce(sum(case when r.fleet_id is null then r.driver_net_fcfa else r.fleet_net_fcfa end), 0) own
    from public.vtc_rides r where r.vehicle_id = v.id and r.driver_id is not null and (coalesce(r.ended_at, r.updated_at) at time zone 'Africa/Abidjan')::date between p_from and p_to
      and r.status in ('terminee', 'annulee_passager')) s
  where v.owner_id = auth.uid() order by v.created_at
$$;
create or replace function public.vtc_fleet_drivers(p_from date, p_to date)
returns table (driver_id uuid, full_name text, phone text, plates text, rides int, stars numeric, ratings int, drops int, net_fcfa bigint)
language sql stable security definer set search_path = public as $$
  with d as (select distinct a.driver_id from public.vtc_assignments a join public.vtc_vehicles v on v.id = a.vehicle_id where v.owner_id = auth.uid() and a.status in ('active', 'terminee'))
  select d.driver_id, p.full_name, case when s.plates is not null then p.phone end, s.plates, r.n, r.a, r.c,
         (select count(*)::int from public.vtc_drops x join public.vtc_vehicles v on v.id = x.vehicle_id where x.driver_id = d.driver_id and v.owner_id = auth.uid() and (x.created_at at time zone 'Africa/Abidjan')::date between p_from and p_to), r.net
  from d join public.profiles p on p.id = d.driver_id
  cross join lateral (select string_agg(v.plate, ', ' order by v.plate) plates from public.vtc_assignments a join public.vtc_vehicles v on v.id = a.vehicle_id where a.driver_id = d.driver_id and v.owner_id = auth.uid() and a.status = 'active') s
  cross join lateral (select count(*) filter (where x.status = 'terminee')::int n, round(avg(x.rating), 1) a, count(x.rating)::int c, coalesce(sum(x.driver_net_fcfa), 0) net from public.vtc_rides x
    where x.driver_id = d.driver_id and x.fleet_id = auth.uid() and (coalesce(x.ended_at, x.updated_at) at time zone 'Africa/Abidjan')::date between p_from and p_to) r
  where s.plates is not null or r.n > 0 order by r.n desc, p.full_name
$$;
-- Relevé : une ligne par course encaissée. Le passager n'y figure pas.
create or replace function public.vtc_fleet_rides(p_from date, p_to date, p_offset int default 0)
returns table (ended_at timestamptz, ref text, plate text, driver text, trip text, status text, gross_fcfa int, commission_fcfa int, driver_fcfa int, owner_fcfa int)
language sql stable security definer set search_path = public as $$
  select coalesce(r.ended_at, r.updated_at), r.ref, v.plate, p.full_name, array_to_string(array[r.pickup] || r.stops || array[r.dropoff], ' → '), r.status::text, r.price_fcfa - r.refunded_fcfa, r.commission_fcfa,
         case when r.fleet_id is null then 0 else r.driver_net_fcfa end, case when r.fleet_id is null then r.driver_net_fcfa else r.fleet_net_fcfa end
  from public.vtc_rides r join public.vtc_vehicles v on v.id = r.vehicle_id join public.profiles p on p.id = r.driver_id
  where v.owner_id = auth.uid() and r.status in ('terminee', 'annulee_passager') and (coalesce(r.ended_at, r.updated_at) at time zone 'Africa/Abidjan')::date between p_from and p_to
  order by 1, r.id offset greatest(p_offset, 0) limit 1000
$$;

-- ========================= NOTIFICATIONS =========================
create or replace function public.vtc_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_topic text := 'vtc:' || new.id; v_what text; r record; v_offer boolean := new.status = 'demande' and (tg_op = 'INSERT' or old.status <> 'demande');
begin
  begin
    v_what := array_to_string(array[new.pickup] || new.stops || array[new.dropoff], ' → ') || case when new.scheduled_at is not null then ', ' || public.notif_at(new.scheduled_at) else '' end || ', ' || public.notif_fcfa(new.price_fcfa);
    if v_offer and new.scheduled_at is null then
      for r in select d.profile_id from public.vtc_drivers d join public.vtc_vehicles v on v.id = d.vehicle_id and v.approved and v.category = new.category
               where d.online and d.profile_id <> new.passenger_id
                 and not exists (select 1 from public.vtc_rides x where x.driver_id = d.profile_id and x.launched and x.status in ('acceptee', 'arrivee', 'en_cours'))
               order by (d.zone = new.pickup) desc, d.updated_at desc limit 50 loop
        perform public.notif_send(r.profile_id, 'offre-' || v_topic, 'Nouvelle course VTC', v_what, '/vtc/chauffeur');
      end loop;
    elsif v_offer then
      for r in select distinct coalesce(a.driver_id, v.owner_id) as who from public.vtc_vehicles v left join public.vtc_assignments a on a.vehicle_id = v.id and a.status = 'active'
               join public.profile_roles p on p.profile_id = coalesce(a.driver_id, v.owner_id) and p.role = 'chauffeur_vtc' and p.status = 'actif'
               where v.approved and not v.paused and v.category = new.category and coalesce(a.driver_id, v.owner_id) <> new.passenger_id limit 100 loop
        perform public.notif_send(r.who, 'offre-' || v_topic, 'Course programmée à prendre', v_what, '/vtc/chauffeur');
      end loop;
    end if;
    if tg_op = 'INSERT' then return null; end if;
    if old.status = 'demande' and new.status <> 'demande' then delete from public.notifications where topic = 'offre-' || v_topic and read_at is null; end if;
    if new.status = 'annulee_passager' then
      perform public.notif_send(new.driver_id, v_topic, 'Le passager a annulé la course', v_what, '/vtc/chauffeur');
    else
      perform public.notif_send(new.passenger_id, v_topic, case when new.status = 'demande' then 'Votre chauffeur s''est désisté : nous en cherchons un autre'
        when new.status = 'acceptee' and not new.launched then 'Chauffeur trouvé pour votre course programmée' when new.status = 'acceptee' then 'Un chauffeur arrive' when new.status = 'arrivee' then 'Votre chauffeur est arrivé'
        when new.status = 'en_cours' then 'Course démarrée' when new.status = 'terminee' then 'Course terminée : notez votre chauffeur'
        when new.status = 'annulee_chauffeur' then 'Le chauffeur a annulé : vous êtes remboursé' else 'Aucun chauffeur disponible : vous êtes remboursé' end, v_what, '/vtc', new.status in ('expiree', 'annulee_chauffeur'));
    end if;
  exception when others then
    raise warning 'notification non envoyée (vtc) : %', sqlerrm;
  end;
  return null;
end;
$$;
drop trigger notif_insert on public.vtc_rides; drop trigger notif_update on public.vtc_rides;
create trigger notif_insert after insert on public.vtc_rides for each row execute function public.vtc_notify();
create trigger notif_update after update on public.vtc_rides for each row when (new.status is distinct from old.status or new.launched is distinct from old.launched) execute function public.vtc_notify();

-- ========================= SÉCURITÉ (lot 13) : heure prévue et personne transportée =========================
create or replace function public.sec_trip(p_service text, p_object uuid, p_uid uuid)
returns table (passenger_id uuid, driver_id uuid, label text, departs_at timestamptz, status text)
language sql stable security definer set search_path = public as $$
  select b.passenger_id, t.driver_id, 'Covoiturage ' || t.origin || ' → ' || t.destination, t.departs_at, b.status::text
    from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id
   where p_service = 'covoiturage' and b.id = p_object and p_uid in (b.passenger_id, t.driver_id)
  union all
  select r.passenger_id, r.driver_id, 'VTC ' || r.pickup || ' → ' || r.dropoff || ' (' || r.ref || ')', case when r.launched and r.scheduled_at > now() then r.updated_at else coalesce(r.scheduled_at, r.created_at) end, r.status::text
    from public.vtc_rides r where p_service = 'vtc' and r.id = p_object and p_uid in (r.passenger_id, r.driver_id)
  union all
  select b.passenger_id, d.driver_id, 'Autocar ' || d.origin || ' → ' || d.destination || ' (' || b.ref || ')', d.departs_at, b.status::text
    from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id
   where p_service = 'autocar' and b.id = p_object and p_uid = b.passenger_id
$$;
create or replace function public.sec_shared(p_token text)
returns table (service text, traveller text, label text, departs_at timestamptz, status text, driver text, vehicle text, delay_min int, updated_at timestamptz)
language sql stable security definer set search_path = public as $$
  select s.service, split_part(coalesce((select r.passenger_name from public.vtc_rides r where s.service = 'vtc' and r.id = s.object_id), p.full_name), ' ', 1), regexp_replace(t.label, ' \([^)]*\)$', ''), t.departs_at,
         case when exists (select 1 from public.vtc_rides r where s.service = 'vtc' and r.id = s.object_id and r.status = 'acceptee' and not r.launched) then 'programmee' else t.status end, nullif(split_part(d.full_name, ' ', 1), ''),
         coalesce((select v.model || ' ' || v.plate from public.vtc_rides r join public.vtc_vehicles v on v.id = r.vehicle_id where s.service = 'vtc' and r.id = s.object_id),
                  (select v.model || ' ' || v.plate from public.bus_bookings b join public.bus_departures x on x.id = b.departure_id join public.bus_vehicles v on v.id = x.vehicle_id where s.service = 'autocar' and b.id = s.object_id)),
         (select x.delay_min from public.bus_bookings b join public.bus_departures x on x.id = b.departure_id where s.service = 'autocar' and b.id = s.object_id), now()
    from public.sec_shares s join public.profiles p on p.id = s.profile_id
    cross join lateral public.sec_trip(s.service, s.object_id, s.profile_id) t
    left join public.profiles d on d.id = t.driver_id
   where s.token = p_token and s.expires_at > now()
$$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'vtc\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('vtc_km', 'vtc_price', 'vtc_trip_km', 'vtc_price_km', 'vtc_minutes', 'vtc_settle', 'vtc_charge_fleet', 'vtc_drive_error', 'vtc_busy', 'vtc_take', 'vtc_release', 'vtc_fleet_check', 'vtc_free_vehicle', 'vtc_notify') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;
