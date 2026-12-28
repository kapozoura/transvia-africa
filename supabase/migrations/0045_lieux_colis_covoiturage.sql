-- Lot 40 — Lieu exact sur une carte pour les colis à domicile et le point de rencontre du covoiturage.
-- Montré seulement aux personnes concernées, effacé quand le trajet est fini ou quand l'adresse écrite change.

alter table public.cities add column lat double precision, add column lon double precision;
update public.cities c set lat = x.lat, lon = x.lon from (values
  ('Abidjan', 5.345, -4.024), ('Bouaké', 7.69, -5.03), ('Korhogo', 9.458, -5.63), ('San Pédro', 4.748, -6.636), ('Yamoussoukro', 6.82, -5.277),
  ('Dakar', 14.716, -17.467), ('Saint-Louis', 16.018, -16.49), ('Thiès', 14.791, -16.926), ('Bamako', 12.639, -8.003), ('Ségou', 13.431, -6.216), ('Sikasso', 11.317, -5.667),
  ('Ouagadougou', 12.371, -1.52), ('Bobo-Dioulasso', 11.177, -4.298), ('Koudougou', 12.253, -2.363), ('Accra', 5.604, -0.187), ('Kumasi', 6.688, -1.624), ('Takoradi', 4.898, -1.76),
  ('Conakry', 9.6, -13.62), ('Kankan', 10.385, -9.306), ('Kindia', 10.057, -12.866)) x(name, lat, lon) where c.name = x.name;

create table public.place_points (
  id bigint generated always as identity primary key,
  leg_id uuid unique references public.colis_legs(id) on delete cascade,
  trip_id uuid unique references public.carpool_trips(id) on delete cascade,
  lat double precision not null,
  lon double precision not null,
  updated_at timestamptz not null default now(),
  check (num_nonnulls(leg_id, trip_id) = 1)
);

-- À 40 km au plus du centre de la ville (Conakry et Abidjan sont très étendues).
create or replace function public.point_check(p_city text, p_lat double precision, p_lon double precision) returns void
language plpgsql stable security definer set search_path = public as $$
declare c public.cities;
begin
  if (p_lat is null) <> (p_lon is null) then raise exception 'Point invalide'; end if;
  if p_lat is null then return; end if;
  select * into c from public.cities where name = p_city;
  if c.lat is null or not coalesce(public.vtc_crow_km(c.lat, c.lon, p_lat, p_lon) <= 40, false) then raise exception 'Ce point est trop loin de la ville : %', p_city; end if;
end;
$$;

-- Sans point : efface. Les colis du même envoi, à la même adresse, reçoivent le même point.
create or replace function public.point_set_leg(p_leg uuid, p_lat double precision default null, p_lon double precision default null) returns int
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels; r record; v_old public.place_points; n int := 0; v_told uuid[] := '{}';
begin
  select * into l from public.colis_legs where id = p_leg; select * into c from public.colis_parcels where id = l.parcel_id;
  if l.id is null or c.sender_id is distinct from auth.uid() then raise exception 'Trajet introuvable'; end if;
  if l.relay_id is not null then raise exception 'Un point relais a déjà son adresse'; end if;
  if l.status not in ('attente', 'disponible', 'prise', 'recupere') or (l.kind = 'collecte' and l.status = 'recupere') then raise exception 'Ce trajet est fini : le lieu ne change plus'; end if;
  perform public.point_check(l.city, p_lat, p_lon);
  for r in select x.id, x.courier_id, x.zone, x.city, x.kind from public.colis_legs x join public.colis_parcels y on y.id = x.parcel_id
           where x.id = p_leg or (c.group_id is not null and y.group_id = c.group_id and x.kind = l.kind and x.relay_id is null and x.city = l.city and x.zone = l.zone and x.address = l.address
             and x.status in ('attente', 'disponible', 'prise', 'recupere') and not (x.kind = 'collecte' and x.status = 'recupere')) order by x.id for update of x loop
    select * into v_old from public.place_points where leg_id = r.id;
    if p_lat is null then delete from public.place_points where leg_id = r.id;
    else insert into public.place_points (leg_id, lat, lon) values (r.id, round(p_lat::numeric, 6), round(p_lon::numeric, 6)) on conflict (leg_id) do update set lat = excluded.lat, lon = excluded.lon, updated_at = now(); end if;
    if p_lat is not null and r.courier_id is not null and not r.courier_id = any(v_told) and (v_old.lat is distinct from round(p_lat::numeric, 6)::double precision or v_old.lon is distinct from round(p_lon::numeric, 6)::double precision) then
      v_told := v_told || r.courier_id;
      perform public.notif_send(r.courier_id, 'lieu:' || r.id, 'Lieu exact indiqué par le client', r.zone || ', ' || r.city, '/colis/coursier');
    end if;
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- p_series : aussi les autres dates du trajet régulier qui ont le même rendez-vous écrit.
create or replace function public.point_set_trip(p_trip uuid, p_lat double precision default null, p_lon double precision default null, p_series boolean default false) returns int
language plpgsql security definer set search_path = public as $$
declare t public.carpool_trips; r record; b record; v_old public.place_points; n int := 0;
begin
  select * into t from public.carpool_trips where id = p_trip and driver_id = auth.uid();
  if not found then raise exception 'Trajet introuvable'; end if;
  if t.status <> 'ouvert' then raise exception 'Ce trajet est fini : le lieu ne change plus'; end if;
  perform public.point_check(t.origin, p_lat, p_lon);
  for r in select x.* from public.carpool_trips x where x.id = p_trip or (p_series and t.series_id is not null and x.series_id = t.series_id and x.driver_id = t.driver_id and x.status = 'ouvert' and x.departs_at > now() and x.origin = t.origin and x.meeting_point is not distinct from t.meeting_point) order by x.id for update loop
    select * into v_old from public.place_points where trip_id = r.id;
    if p_lat is null then delete from public.place_points where trip_id = r.id;
    else insert into public.place_points (trip_id, lat, lon) values (r.id, round(p_lat::numeric, 6), round(p_lon::numeric, 6)) on conflict (trip_id) do update set lat = excluded.lat, lon = excluded.lon, updated_at = now(); end if;
    if p_lat is not null and (v_old.lat is distinct from round(p_lat::numeric, 6)::double precision or v_old.lon is distinct from round(p_lon::numeric, 6)::double precision) then
      for b in select id, passenger_id from public.carpool_bookings where trip_id = r.id and status in ('en_attente', 'confirmee') and (from_city is null or from_city = r.origin) loop
        perform public.notif_send(b.passenger_id, 'rendez-vous:' || b.id, 'Point de rencontre placé sur la carte', r.origin || ' → ' || r.destination || ', ' || public.notif_at(r.departs_at), '/covoiturage/reservations');
      end loop;
    end if;
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- Colis : l'expéditeur, et le coursier tant qu'il a la mission. Covoiturage : le conducteur et les passagers qui montent à la ville de départ.
create or replace function public.points_get(p_legs uuid[] default '{}', p_trips uuid[] default '{}') returns table (object_id uuid, lat double precision, lon double precision)
language sql stable security definer set search_path = public as $$
  select l.id, p.lat, p.lon from public.place_points p join public.colis_legs l on l.id = p.leg_id join public.colis_parcels c on c.id = l.parcel_id
  where l.id = any(p_legs[1:300]) and (c.sender_id = auth.uid() or (l.courier_id = auth.uid() and l.status in ('prise', 'recupere')))
  union all
  select t.id, p.lat, p.lon from public.place_points p join public.carpool_trips t on t.id = p.trip_id
  where t.id = any(p_trips[1:300]) and t.status = 'ouvert' and (t.driver_id = auth.uid() or exists (select 1 from public.carpool_bookings b where b.trip_id = t.id and b.passenger_id = auth.uid() and b.status in ('en_attente', 'confirmee') and (b.from_city is null or b.from_city = t.origin)))
$$;

create or replace function public.points_forget() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_table_name = 'colis_legs' then delete from public.place_points where leg_id = new.id; else delete from public.place_points where trip_id = new.id; end if;
  return null;
end;
$$;
create trigger points_forget after update on public.colis_legs for each row
  when (new.status in ('retour', 'terminee', 'echouee', 'annulee') or (new.kind = 'collecte' and new.status = 'recupere') or new.address is distinct from old.address or new.zone is distinct from old.zone) execute function public.points_forget();
create trigger points_forget after update on public.carpool_trips for each row
  when (new.status <> 'ouvert' or new.meeting_point is distinct from old.meeting_point) execute function public.points_forget();

alter table public.place_points enable row level security;
revoke all on public.place_points from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('point_check', 'point_set_leg', 'point_set_trip', 'points_get', 'points_forget') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('point_check', 'points_forget') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
