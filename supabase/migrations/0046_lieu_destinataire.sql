-- Lot 41 — Le destinataire d'un colis livré à domicile indique lui-même le lieu, avec un lien personnel et sans compte.
-- Le lien ne sert qu'à cela : il ne contient pas le code de retrait et cesse de marcher quand le colis est livré.

alter table public.colis_legs add column place_token text not null default replace(gen_random_uuid()::text, '-', ''), add column place_changes int not null default 0;
create unique index colis_legs_token_idx on public.colis_legs (place_token);
alter table public.place_points alter column lat drop not null, alter column lon drop not null, add column note text not null default '', add column by_recipient boolean not null default false,
  add check ((lat is null) = (lon is null)), add check (lat is not null or note <> '');

create or replace function public.point_leg_open(l public.colis_legs) returns boolean
language sql immutable set search_path = public as $$ select l.kind = 'livraison' and l.relay_id is null and l.status in ('attente', 'disponible', 'prise', 'recupere') $$;

-- Liens à envoyer : pour l'expéditeur seulement.
create or replace function public.point_links(p_parcels uuid[]) returns table (parcel_id uuid, token text)
language sql stable security definer set search_path = public as $$
  select l.parcel_id, l.place_token from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id where c.id = any(p_parcels[1:50]) and c.sender_id = auth.uid() and public.point_leg_open(l)
$$;

-- Page du destinataire. Aucun code, aucun téléphone, aucun nom de famille.
create or replace function public.point_link_get(p_token text) returns table (ref text, sender text, recipient text, city text, zone text, address text, slot_at timestamptz, lat double precision, lon double precision, note text)
language sql stable security definer set search_path = public as $$
  select c.ref, split_part(s.full_name, ' ', 1), split_part(l.contact_name, ' ', 1), l.city, l.zone, l.address, l.slot_at, p.lat, p.lon, coalesce(p.note, '')
  from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id join public.profiles s on s.id = c.sender_id left join public.place_points p on p.leg_id = l.id
  where l.place_token = p_token and length(p_token) = 32 and public.point_leg_open(l)
$$;

create or replace function public.point_link_set(p_token text, p_lat double precision default null, p_lon double precision default null, p_note text default '') returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels; r record; v_note text := left(trim(regexp_replace(coalesce(p_note, ''), '\s+', ' ', 'g')), 140); v_told uuid[] := '{}'; v_lat double precision := round(p_lat::numeric, 6); v_lon double precision := round(p_lon::numeric, 6);
begin
  select * into l from public.colis_legs where place_token = p_token and length(p_token) = 32 for update;
  if not found or not public.point_leg_open(l) then raise exception 'Ce lien n''est plus valable'; end if;
  if l.place_changes >= 20 then raise exception 'Trop de changements : appelez l''expéditeur'; end if;
  perform public.point_check(l.city, p_lat, p_lon);
  if p_lat is null and v_note = '' then raise exception 'Placez le repère sur la carte ou écrivez une indication'; end if;
  select * into c from public.colis_parcels where id = l.parcel_id;
  if exists (select 1 from public.place_points p where p.leg_id = l.id and p.lat is not distinct from v_lat and p.lon is not distinct from v_lon and p.note = v_note) then return; end if;
  update public.colis_legs set place_changes = place_changes + 1 where id = l.id;
  -- Les autres colis du même envoi, à la même adresse, arrivent à la même porte.
  for r in select x.id, x.courier_id, x.zone, x.city from public.colis_legs x join public.colis_parcels y on y.id = x.parcel_id
           where x.id = l.id or (c.group_id is not null and y.group_id = c.group_id and public.point_leg_open(x) and x.city = l.city and x.zone = l.zone and x.address = l.address) order by x.id for update of x loop
    insert into public.place_points (leg_id, lat, lon, note, by_recipient) values (r.id, v_lat, v_lon, v_note, true)
      on conflict (leg_id) do update set lat = excluded.lat, lon = excluded.lon, note = excluded.note, by_recipient = true, updated_at = now();
    if r.courier_id is not null and not r.courier_id = any(v_told) then
      v_told := v_told || r.courier_id;
      perform public.notif_send(r.courier_id, 'lieu:' || r.id, 'Lieu exact indiqué par le destinataire', r.zone || ', ' || r.city, '/colis/coursier');
    end if;
  end loop;
  perform public.notif_send(c.sender_id, 'lieu-client:' || c.id, 'Le destinataire a indiqué le lieu exact', c.ref, '/colis');
end;
$$;

-- L'expéditeur qui déplace le repère garde l'indication écrite par le destinataire.
drop function public.points_get(uuid[], uuid[]);
create function public.points_get(p_legs uuid[] default '{}', p_trips uuid[] default '{}') returns table (object_id uuid, lat double precision, lon double precision, note text, by_recipient boolean)
language sql stable security definer set search_path = public as $$
  select l.id, p.lat, p.lon, p.note, p.by_recipient from public.place_points p join public.colis_legs l on l.id = p.leg_id join public.colis_parcels c on c.id = l.parcel_id
  where l.id = any(p_legs[1:300]) and (c.sender_id = auth.uid() or (l.courier_id = auth.uid() and l.status in ('prise', 'recupere')))
  union all
  select t.id, p.lat, p.lon, p.note, p.by_recipient from public.place_points p join public.carpool_trips t on t.id = p.trip_id
  where t.id = any(p_trips[1:300]) and t.status = 'ouvert' and (t.driver_id = auth.uid() or exists (select 1 from public.carpool_bookings b where b.trip_id = t.id and b.passenger_id = auth.uid() and b.status in ('en_attente', 'confirmee') and (b.from_city is null or b.from_city = t.origin)))
$$;

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('point_leg_open', 'point_links', 'point_link_get', 'point_link_set', 'points_get') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname <> 'point_leg_open' then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.proname in ('point_link_get', 'point_link_set') then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
