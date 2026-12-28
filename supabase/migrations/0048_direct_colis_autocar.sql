-- Lot 45 — Position en direct du coursier (colis à domicile) et de l'autocar, si le coursier ou le chauffeur le veut bien.
-- Une seule position par personne : la dernière, pour une seule mission à la fois. Aucun historique ; tout est effacé à la fin.

create table public.live_spots (
  owner_id uuid primary key references public.profiles(id) on delete cascade,
  leg_id uuid unique references public.colis_legs(id) on delete cascade,
  departure_id uuid unique references public.bus_departures(id) on delete cascade,
  lat double precision not null,
  lon double precision not null,
  accuracy_m int,
  near_told boolean not null default false,
  at timestamptz not null default now(),
  check (num_nonnulls(leg_id, departure_id) = 1)
);

-- Colis : trajet à domicile, coursier en route vers l'expéditeur, ou vers le destinataire avec le colis en main.
create or replace function public.live_leg_open(l public.colis_legs) returns boolean
language sql immutable set search_path = public as $$ select l.relay_id is null and l.courier_id is not null and ((l.kind = 'collecte' and l.status = 'prise') or (l.kind = 'livraison' and l.status = 'recupere')) $$;

-- Répond faux quand il n'y a plus rien à suivre : la page arrête alors de lire la position.
create or replace function public.live_here(p_kind text, p_id uuid, p_lat double precision, p_lon double precision, p_accuracy double precision default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; v public.live_spots; s public.place_points; c public.colis_parcels;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_lat is null or p_lon is null or not (p_lat between -90 and 90) or not (p_lon between -180 and 180) then raise exception 'Position invalide'; end if;
  if p_kind = 'colis' then
    select * into l from public.colis_legs where id = p_id and courier_id = auth.uid() for share;
    if not found or not public.live_leg_open(l) then return false; end if;
  elsif p_kind = 'autocar' then
    perform 1 from public.bus_departures where id = p_id and driver_id = auth.uid() and status = 'en_route' for share;
    if not found then return false; end if;
  else return false; end if;
  -- Changer de mission déplace la position : le client précédent ne la voit plus.
  delete from public.live_spots where owner_id = auth.uid() and coalesce(leg_id, departure_id) <> p_id;
  delete from public.live_spots where owner_id <> auth.uid() and (leg_id = p_id or departure_id = p_id);
  insert into public.live_spots as x (owner_id, leg_id, departure_id, lat, lon, accuracy_m)
    values (auth.uid(), case when p_kind = 'colis' then p_id end, case when p_kind = 'autocar' then p_id end, round(p_lat::numeric, 5), round(p_lon::numeric, 5), least(greatest(p_accuracy, 0), 99999)::int)
    on conflict (owner_id) do update set lat = excluded.lat, lon = excluded.lon, accuracy_m = excluded.accuracy_m, at = now() where x.at < now() - interval '3 seconds'
    returning * into v;
  -- À moins de 500 m du lieu exact, s'il est connu.
  if found and p_kind = 'colis' and not v.near_told and coalesce(v.accuracy_m, 0) <= 300 then
    select * into s from public.place_points where leg_id = p_id and lat is not null;
    if found and public.vtc_crow_km(s.lat, s.lon, v.lat, v.lon) < 0.5 then
      update public.live_spots set near_told = true where owner_id = auth.uid();
      select * into c from public.colis_parcels where id = l.parcel_id;
      if not exists (select 1 from public.notifications where profile_id = c.sender_id and topic = 'proche-colis:' || l.id and created_at > now() - interval '2 hours') then
        perform public.notif_send(c.sender_id, 'proche-colis:' || l.id, case when l.kind = 'collecte' then 'Votre coursier est tout près' else 'Le coursier arrive chez le destinataire' end, c.ref, '/colis');
      end if;
    end if;
  end if;
  return true;
end;
$$;

create or replace function public.live_stop(p_id uuid) returns void
language sql security definer set search_path = public as $$ delete from public.live_spots where owner_id = auth.uid() and (leg_id = p_id or departure_id = p_id) $$;

-- Colis : l'expéditeur, aussi pour les autres colis du même envoi à la même adresse. Autocar : le voyageur monté à bord, jamais un simple acheteur de billet.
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
$$;

-- Avec un lien, sans compte : le proche d'un voyageur à bord, ou le destinataire d'une livraison à domicile.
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
$$;

create or replace function public.live_forget() returns trigger
language plpgsql security definer set search_path = public as $$ begin delete from public.live_spots where leg_id = new.id or departure_id = new.id; return null; end; $$;
create trigger live_forget after update on public.colis_legs for each row
  when (new.status is distinct from old.status or new.courier_id is distinct from old.courier_id or new.address is distinct from old.address or new.zone is distinct from old.zone or new.attempts is distinct from old.attempts) execute function public.live_forget();
create trigger live_forget after update of status, driver_id on public.bus_departures for each row
  when (new.status <> 'en_route' or new.driver_id is distinct from old.driver_id) execute function public.live_forget();

-- Pas de position en direct dans le fichier de sauvegarde.
create or replace function public.backup_skip() returns text[] language sql immutable set search_path = public as $$ select array['push_keys', 'push_tickets', 'push_jobs', 'push_devices', 'sec_pin_unlocks', 'vtc_live', 'live_spots', 'bus_holds'] $$;

alter table public.live_spots enable row level security;
revoke all on public.live_spots from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('live_leg_open', 'live_here', 'live_stop', 'live_where', 'live_where_shared', 'live_forget') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('live_leg_open', 'live_forget') then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.proname = 'live_where_shared' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
