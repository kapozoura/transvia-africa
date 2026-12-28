-- Lot 38 — Point exact de départ et d'arrivée d'une course VTC, choisi sur une carte, avec un repère écrit.
-- Le prix reste celui des quartiers. Le chauffeur ne voit les points qu'après avoir pris la course ; tout est effacé à la fin.

create table public.vtc_spots (
  ride_id uuid not null references public.vtc_rides(id) on delete cascade,
  side text not null check (side in ('depart', 'arrivee')),
  lat double precision,
  lon double precision,
  note text not null default '',
  updated_at timestamptz not null default now(),
  primary key (ride_id, side),
  check ((lat is null) = (lon is null)),
  check (lat is not null or note <> '')
);

create or replace function public.vtc_crow_km(p_lat1 double precision, p_lon1 double precision, p_lat2 double precision, p_lon2 double precision) returns double precision
language sql immutable set search_path = public as $$
  select 2 * 6371 * asin(least(1, sqrt(power(sin(radians(p_lat2 - p_lat1) / 2), 2) + cos(radians(p_lat1)) * cos(radians(p_lat2)) * power(sin(radians(p_lon2 - p_lon1) / 2), 2))))
$$;
-- Un point reste dans son quartier : à 8 km au plus de son centre, et pas nettement plus près d'un autre (2 km de marge, les limites sont approchées).
create or replace function public.vtc_spot_ok(p_zone text, p_lat double precision, p_lon double precision) returns boolean
language sql stable set search_path = public as $$
  select coalesce((select d.km <= 8 and d.km <= d.near + 2 from (select public.vtc_crow_km(z.lat, z.lon, p_lat, p_lon) as km, (select min(public.vtc_crow_km(y.lat, y.lon, p_lat, p_lon)) from public.vtc_zones y) as near from public.vtc_zones z where z.name = p_zone) d), false)
$$;

-- Sans point ni repère : efface.
create or replace function public.vtc_spot_set(p_ride uuid, p_side text, p_lat double precision default null, p_lon double precision default null, p_note text default '') returns void
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides; v_zone text; v_note text := left(trim(regexp_replace(coalesce(p_note, ''), '\s+', ' ', 'g')), 140); v_old public.vtc_spots;
begin
  select * into r from public.vtc_rides where id = p_ride and passenger_id = auth.uid() for update;
  if not found then raise exception 'Course introuvable'; end if;
  if p_side is null or p_side not in ('depart', 'arrivee') then raise exception 'Point invalide'; end if;
  if r.status not in ('demande', 'acceptee', 'arrivee', 'en_cours') then raise exception 'Cette course est finie'; end if;
  if p_side = 'depart' and r.status = 'en_cours' then raise exception 'La course a démarré : le départ ne change plus'; end if;
  if (p_lat is null) <> (p_lon is null) then raise exception 'Point invalide'; end if;
  v_zone := case when p_side = 'depart' then r.pickup else r.dropoff end;
  if p_lat is not null and not public.vtc_spot_ok(v_zone, p_lat, p_lon) then raise exception 'Ce point est trop loin du quartier % : le prix ne serait plus le bon', v_zone; end if;
  select * into v_old from public.vtc_spots where ride_id = p_ride and side = p_side;
  if p_lat is null and v_note = '' then delete from public.vtc_spots where ride_id = p_ride and side = p_side;
  else
    insert into public.vtc_spots (ride_id, side, lat, lon, note) values (p_ride, p_side, round(p_lat::numeric, 6), round(p_lon::numeric, 6), v_note)
      on conflict (ride_id, side) do update set lat = excluded.lat, lon = excluded.lon, note = excluded.note, updated_at = now();
  end if;
  if r.driver_id is not null and (v_old.lat is distinct from round(p_lat::numeric, 6)::double precision or v_old.lon is distinct from round(p_lon::numeric, 6)::double precision or coalesce(v_old.note, '') <> v_note) then
    perform public.notif_send(r.driver_id, 'point-vtc:' || r.id, case when p_side = 'depart' then 'Point de départ précisé' else 'Point d''arrivée précisé' end, r.pickup || ' → ' || r.dropoff, '/vtc/chauffeur');
  end if;
end;
$$;

-- Le passager voit ses points ; le chauffeur seulement pendant qu'il a la course.
create or replace function public.vtc_spots_get(p_rides uuid[]) returns table (ride_id uuid, side text, lat double precision, lon double precision, note text)
language sql stable security definer set search_path = public as $$
  select s.ride_id, s.side, s.lat, s.lon, s.note from public.vtc_spots s join public.vtc_rides r on r.id = s.ride_id
  where s.ride_id = any(p_rides[1:50]) and r.status in ('demande', 'acceptee', 'arrivee', 'en_cours') and (r.passenger_id = auth.uid() or (r.driver_id = auth.uid() and r.status <> 'demande'))
$$;

-- Course finie : on ne garde pas où la personne a été prise et déposée.
create or replace function public.vtc_spots_forget() returns trigger
language plpgsql security definer set search_path = public as $$ begin delete from public.vtc_spots where ride_id = new.id; return null; end; $$;
create trigger spots_forget after update of status on public.vtc_rides for each row when (new.status not in ('demande', 'acceptee', 'arrivee', 'en_cours')) execute function public.vtc_spots_forget();

alter table public.vtc_spots enable row level security;
revoke all on public.vtc_spots from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('vtc_crow_km', 'vtc_spot_ok', 'vtc_spot_set', 'vtc_spots_get', 'vtc_spots_forget') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('vtc_spot_set', 'vtc_spots_get') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
