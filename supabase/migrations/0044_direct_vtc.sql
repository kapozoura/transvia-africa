-- Lot 39 — Position du chauffeur VTC en direct, s'il le veut bien, pendant une course seulement.
-- Une seule position gardée par course : la dernière. Aucun historique ; tout est effacé quand la course se termine ou change de chauffeur.

create table public.vtc_live (
  ride_id uuid primary key references public.vtc_rides(id) on delete cascade,
  driver_id uuid not null references public.profiles(id) on delete cascade,
  lat double precision not null,
  lon double precision not null,
  accuracy_m int,
  near_told boolean not null default false,
  at timestamptz not null default now()
);
create index vtc_live_driver_idx on public.vtc_live (driver_id);

-- Envoyée par la page du chauffeur. Répond faux quand il n'y a plus de course à suivre : la page arrête alors de lire la position.
create or replace function public.vtc_here(p_ride uuid, p_lat double precision, p_lon double precision, p_accuracy double precision default null) returns boolean
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides; s public.vtc_spots; v public.vtc_live;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_lat is null or p_lon is null or not (p_lat between -90 and 90) or not (p_lon between -180 and 180) then raise exception 'Position invalide'; end if;
  select * into r from public.vtc_rides where id = p_ride and driver_id = auth.uid() and launched and status in ('acceptee', 'arrivee', 'en_cours') for share;
  if not found then return false; end if;
  insert into public.vtc_live as l (ride_id, driver_id, lat, lon, accuracy_m) values (p_ride, auth.uid(), round(p_lat::numeric, 5), round(p_lon::numeric, 5), least(greatest(p_accuracy, 0), 99999)::int)
    on conflict (ride_id) do update set lat = excluded.lat, lon = excluded.lon, accuracy_m = excluded.accuracy_m, at = now() where l.driver_id = excluded.driver_id and l.at < now() - interval '3 seconds'
    returning * into v;
  -- Une fois par course, à moins de 500 m du point exact choisi par le client.
  if found and r.status = 'acceptee' and not v.near_told and coalesce(v.accuracy_m, 0) <= 300 then
    select * into s from public.vtc_spots where ride_id = p_ride and side = 'depart' and lat is not null;
    if found and public.vtc_crow_km(s.lat, s.lon, v.lat, v.lon) < 0.5 then
      update public.vtc_live set near_told = true where ride_id = p_ride;
      perform public.notif_send(r.passenger_id, 'proche-vtc:' || r.id, 'Votre chauffeur est tout près', r.pickup || ' → ' || r.dropoff, '/vtc');
    end if;
  end if;
  return true;
end;
$$;
create or replace function public.vtc_here_stop(p_ride uuid) returns void
language sql security definer set search_path = public as $$ delete from public.vtc_live where ride_id = p_ride and driver_id = auth.uid() $$;

-- Dernière position, avec son âge. Au-delà de 15 minutes, elle n'aide plus personne.
create or replace function public.vtc_where(p_ride uuid) returns table (lat double precision, lon double precision, accuracy_m int, age_s int)
language sql stable security definer set search_path = public as $$
  select l.lat, l.lon, l.accuracy_m, extract(epoch from now() - l.at)::int from public.vtc_live l join public.vtc_rides r on r.id = l.ride_id and r.driver_id = l.driver_id
  where l.ride_id = p_ride and r.passenger_id = auth.uid() and r.status in ('acceptee', 'arrivee', 'en_cours') and l.at > now() - interval '15 minutes'
$$;
-- Pour le proche qui a le lien de partage : seulement quand le voyageur est à bord.
create or replace function public.vtc_where_shared(p_token text) returns table (lat double precision, lon double precision, accuracy_m int, age_s int)
language sql stable security definer set search_path = public as $$
  select l.lat, l.lon, l.accuracy_m, extract(epoch from now() - l.at)::int from public.sec_shares s join public.vtc_rides r on r.id = s.object_id and r.passenger_id = s.profile_id join public.vtc_live l on l.ride_id = r.id and l.driver_id = r.driver_id
  where s.token = p_token and s.service = 'vtc' and s.expires_at > now() and r.status = 'en_cours' and l.at > now() - interval '15 minutes'
$$;

create or replace function public.vtc_live_forget() returns trigger
language plpgsql security definer set search_path = public as $$ begin delete from public.vtc_live where ride_id = new.id; return null; end; $$;
create trigger live_forget after update of status, driver_id on public.vtc_rides for each row
  when (new.status not in ('acceptee', 'arrivee', 'en_cours') or new.driver_id is distinct from old.driver_id) execute function public.vtc_live_forget();

alter table public.vtc_live enable row level security;
revoke all on public.vtc_live from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('vtc_here', 'vtc_here_stop', 'vtc_where', 'vtc_where_shared', 'vtc_live_forget') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname <> 'vtc_live_forget' then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.proname = 'vtc_where_shared' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
