-- Lot 46 — Position en direct du conducteur de covoiturage et du camion de fret, si la personne le veut bien.
-- Même table et mêmes règles que le lot 45 : une seule position par personne, la dernière, effacée à la fin.

alter table public.live_spots add column trip_id uuid unique references public.carpool_trips(id) on delete cascade, add column mission_id uuid unique references public.fret_missions(id) on delete cascade;
alter table public.live_spots drop constraint live_spots_check, add constraint live_spots_check check (num_nonnulls(leg_id, departure_id, trip_id, mission_id) = 1);

-- Covoiturage : de 2 h avant le départ, comme la prise en charge, à 24 h après.
create or replace function public.live_trip_open(t public.carpool_trips) returns boolean
language sql stable set search_path = public as $$ select t.status = 'ouvert' and now() between t.departs_at - interval '2 hours' and t.departs_at + interval '24 hours' $$;

create or replace function public.live_here(p_kind text, p_id uuid, p_lat double precision, p_lon double precision, p_accuracy double precision default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; t public.carpool_trips; v public.live_spots; s public.place_points; c public.colis_parcels; b record;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_lat is null or p_lon is null or not (p_lat between -90 and 90) or not (p_lon between -180 and 180) then raise exception 'Position invalide'; end if;
  if p_kind = 'colis' then
    select * into l from public.colis_legs where id = p_id and courier_id = auth.uid() for share;
    if not found or not public.live_leg_open(l) then return false; end if;
  elsif p_kind = 'autocar' then
    perform 1 from public.bus_departures where id = p_id and driver_id = auth.uid() and status = 'en_route' for share;
    if not found then return false; end if;
  elsif p_kind = 'covoiturage' then
    select * into t from public.carpool_trips where id = p_id and driver_id = auth.uid() for share;
    if not found or not public.live_trip_open(t) then return false; end if;
  elsif p_kind = 'fret' then
    perform 1 from public.fret_missions where id = p_id and driver_id = auth.uid() and status = 'en_cours' for share;
    if not found then return false; end if;
  else return false; end if;
  -- Changer de mission déplace la position : le client précédent ne la voit plus.
  delete from public.live_spots where owner_id = auth.uid() and coalesce(leg_id, departure_id, trip_id, mission_id) <> p_id;
  delete from public.live_spots where owner_id <> auth.uid() and p_id in (leg_id, departure_id, trip_id, mission_id);
  insert into public.live_spots as x (owner_id, leg_id, departure_id, trip_id, mission_id, lat, lon, accuracy_m)
    values (auth.uid(), case when p_kind = 'colis' then p_id end, case when p_kind = 'autocar' then p_id end, case when p_kind = 'covoiturage' then p_id end, case when p_kind = 'fret' then p_id end, round(p_lat::numeric, 5), round(p_lon::numeric, 5), least(greatest(p_accuracy, 0), 99999)::int)
    on conflict (owner_id) do update set lat = excluded.lat, lon = excluded.lon, accuracy_m = excluded.accuracy_m, at = now() where x.at < now() - interval '3 seconds'
    returning * into v;
  -- À moins de 500 m du lieu exact, s'il est connu.
  if found and p_kind in ('colis', 'covoiturage') and not v.near_told and coalesce(v.accuracy_m, 0) <= 300 then
    select * into s from public.place_points where p_id in (leg_id, trip_id) and lat is not null;
    if found and public.vtc_crow_km(s.lat, s.lon, v.lat, v.lon) < 0.5 then
      update public.live_spots set near_told = true where owner_id = auth.uid();
      if p_kind = 'colis' then
        select * into c from public.colis_parcels where id = l.parcel_id;
        if not exists (select 1 from public.notifications where profile_id = c.sender_id and topic = 'proche-colis:' || l.id and created_at > now() - interval '2 hours') then
          perform public.notif_send(c.sender_id, 'proche-colis:' || l.id, case when l.kind = 'collecte' then 'Votre coursier est tout près' else 'Le coursier arrive chez le destinataire' end, c.ref, '/colis');
        end if;
      else
        -- Seulement ceux qui attendent à ce point de rencontre.
        for b in select id, passenger_id from public.carpool_bookings k where k.trip_id = p_id and k.status = 'confirmee' and k.boarded_at is null and (k.from_city is null or k.from_city = t.origin)
                   and not exists (select 1 from public.notifications n where n.profile_id = k.passenger_id and n.topic = 'proche-covoiturage:' || k.id) loop
          perform public.notif_send(b.passenger_id, 'proche-covoiturage:' || b.id, 'Votre conducteur est tout près', t.origin || ' → ' || t.destination, '/covoiturage/reservations');
        end loop;
      end if;
    end if;
  end if;
  return true;
end;
$$;

create or replace function public.live_stop(p_id uuid) returns void
language sql security definer set search_path = public as $$ delete from public.live_spots where owner_id = auth.uid() and p_id in (leg_id, departure_id, trip_id, mission_id) $$;

-- Covoiturage : passager confirmé. Avant de monter, seulement autour de son heure ; à bord, jusqu'à la fin.
create or replace function public.live_booking_sees(b public.carpool_bookings, t public.carpool_trips, p_at timestamptz) returns boolean
language sql stable set search_path = public as $$
  select b.status = 'confirmee' and public.live_trip_open(t) and case when b.boarded_at is not null then p_at > now() - interval '60 minutes'
    else p_at > now() - interval '15 minutes' and now() < t.departs_at + case when b.from_city is null or b.from_city = t.origin then interval '1 hour' else interval '12 hours' end end
$$;

create or replace function public.live_where(p_kind text, p_id uuid) returns table (lat double precision, lon double precision, accuracy_m int, age_s int)
language sql stable security definer set search_path = public as $$
  select x.lat, x.lon, x.accuracy_m, extract(epoch from now() - x.at)::int
  from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id
  join public.live_spots x on x.owner_id = l.courier_id join public.colis_legs l2 on l2.id = x.leg_id join public.colis_parcels c2 on c2.id = l2.parcel_id
  where p_kind = 'colis' and l.id = p_id and c.sender_id = auth.uid() and public.live_leg_open(l) and public.live_leg_open(l2) and x.at > now() - interval '15 minutes'
    and (l2.id = l.id or (c.group_id is not null and c2.group_id = c.group_id and l2.kind = l.kind and l2.city = l.city and l2.zone = l.zone and l2.address = l.address))
  union all
  select x.lat, x.lon, x.accuracy_m, extract(epoch from now() - x.at)::int
  from public.bus_departures d join public.live_spots x on x.departure_id = d.id and x.owner_id = d.driver_id
  where p_kind = 'autocar' and d.id = p_id and d.status = 'en_route' and x.at > now() - interval '60 minutes'
    and exists (select 1 from public.bus_bookings b where b.departure_id = d.id and b.passenger_id = auth.uid() and b.status = 'embarque')
  union all
  -- p_id : la réservation du passager.
  select x.lat, x.lon, x.accuracy_m, extract(epoch from now() - x.at)::int
  from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id join public.live_spots x on x.trip_id = t.id and x.owner_id = t.driver_id
  where p_kind = 'covoiturage' and b.id = p_id and b.passenger_id = auth.uid() and public.live_booking_sees(b, t, x.at)
  union all
  -- Fret : le client, une fois sa marchandise chargée. Un camion peut porter les marchandises de plusieurs clients pour la même route.
  select x.lat, x.lon, x.accuracy_m, extract(epoch from now() - x.at)::int
  from public.fret_missions m join public.live_spots x on x.owner_id = m.driver_id join public.fret_missions m2 on m2.id = x.mission_id
  where p_kind = 'fret' and m.id = p_id and m.shipper_id = auth.uid() and m.status = 'en_cours' and m2.status = 'en_cours' and m2.truck_id = m.truck_id and x.at > now() - interval '60 minutes'
$$;

create or replace function public.live_where_shared(p_kind text, p_token text) returns table (lat double precision, lon double precision, accuracy_m int, age_s int)
language sql stable security definer set search_path = public as $$
  select x.lat, x.lon, x.accuracy_m, extract(epoch from now() - x.at)::int
  from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id
  join public.live_spots x on x.owner_id = l.courier_id join public.colis_legs l2 on l2.id = x.leg_id join public.colis_parcels c2 on c2.id = l2.parcel_id
  where p_kind = 'colis' and length(p_token) = 32 and l.place_token = p_token and l.kind = 'livraison' and public.live_leg_open(l) and public.live_leg_open(l2) and x.at > now() - interval '15 minutes'
    and (l2.id = l.id or (c.group_id is not null and c2.group_id = c.group_id and l2.kind = l.kind and l2.city = l.city and l2.zone = l.zone and l2.address = l.address))
  union all
  select x.lat, x.lon, x.accuracy_m, extract(epoch from now() - x.at)::int
  from public.sec_shares s join public.bus_bookings b on b.id = s.object_id and b.passenger_id = s.profile_id join public.bus_departures d on d.id = b.departure_id
  join public.live_spots x on x.departure_id = d.id and x.owner_id = d.driver_id
  where p_kind = 'autocar' and s.token = p_token and s.service = 'autocar' and s.expires_at > now() and b.status = 'embarque' and d.status = 'en_route' and x.at > now() - interval '60 minutes'
  union all
  -- Le proche ne voit la voiture que lorsque le passager est à bord.
  select x.lat, x.lon, x.accuracy_m, extract(epoch from now() - x.at)::int
  from public.sec_shares s join public.carpool_bookings b on b.id = s.object_id and b.passenger_id = s.profile_id join public.carpool_trips t on t.id = b.trip_id
  join public.live_spots x on x.trip_id = t.id and x.owner_id = t.driver_id
  where p_kind = 'covoiturage' and s.token = p_token and s.service = 'covoiturage' and s.expires_at > now() and b.boarded_at is not null and public.live_booking_sees(b, t, x.at)
$$;

create or replace function public.live_forget() returns trigger
language plpgsql security definer set search_path = public as $$ begin delete from public.live_spots where new.id in (leg_id, departure_id, trip_id, mission_id); return null; end; $$;
create trigger live_forget after update of status, driver_id on public.carpool_trips for each row
  when (new.status <> 'ouvert' or new.driver_id is distinct from old.driver_id) execute function public.live_forget();
create trigger live_forget after update of status, driver_id, truck_id on public.fret_missions for each row
  when (new.status <> 'en_cours' or new.driver_id is distinct from old.driver_id or new.truck_id is distinct from old.truck_id) execute function public.live_forget();

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('live_trip_open', 'live_booking_sees') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
  end loop;
end $$;
