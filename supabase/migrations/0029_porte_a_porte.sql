-- Lot 23 — VTC rattaché à un billet d'autocar, favoris, signature à la remise d'un colis, annonce de location retirée et relevé du loueur.
-- Hypothèses à valider : arrivée à la gare 45 minutes avant le départ ; VTC 20 minutes après l'arrivée prévue ; 30 favoris par personne.

-- ========================= VTC RATTACHÉ À UN BILLET =========================
alter table public.bus_companies add column station_zone text references public.vtc_zones(name);
create or replace function public.bus_station_set(p_zone text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if nullif(p_zone, '') is not null and not exists (select 1 from public.vtc_zones where name = p_zone) then raise exception 'Quartier inconnu'; end if;
  update public.bus_companies set station_zone = nullif(p_zone, '') where id = public.bus_my_company();
  if not found then raise exception 'Réservé à la compagnie'; end if;
end;
$$;
create or replace function public.bus_station_get() returns text
language sql stable security definer set search_path = public as $$ select station_zone from public.bus_companies where id = public.bus_my_company() $$;

create table public.bus_rides (
  ride_id uuid primary key references public.vtc_rides(id),
  booking_id uuid not null references public.bus_bookings(id),
  kind text not null check (kind in ('aller', 'retour')),          -- aller : vers la gare ; retour : depuis la gare
  gap interval not null,                                            -- écart entre l'heure de l'autocar et celle du VTC
  created_at timestamptz not null default now()
);
create index bus_rides_booking_idx on public.bus_rides (booking_id);
-- Heure de prise en charge. Aller : à la gare 45 minutes avant le départ, retard annoncé compris. Retour : 20 minutes après l'arrivée prévue.
create or replace function public.bus_ride_gap(p_kind text, p_minutes int) returns interval
language sql immutable set search_path = public as $$ select case p_kind when 'aller' then make_interval(mins => -(45 + (ceil(p_minutes / 5.0) * 5)::int)) when 'retour' then interval '20 minutes' end $$;
create or replace function public.bus_ride_base(p_departure uuid, p_kind text) returns timestamptz
language sql stable security definer set search_path = public as $$ select case p_kind when 'aller' then departs_at else arrives_at end + make_interval(mins => delay_min) from public.bus_departures where id = p_departure $$;
-- Vérifie la demande et renvoie les deux quartiers dans l'ordre de la course.
create or replace function public.bus_ride_path(p_booking uuid, p_kind text, p_zone text, p_station text) returns table (departure_id uuid, pickup text, dropoff text)
language plpgsql stable security definer set search_path = public as $$
declare b public.bus_bookings; d public.bus_departures; v_station text;
begin
  select * into b from public.bus_bookings where id = p_booking and passenger_id = auth.uid();
  if b.id is null or b.status not in ('confirme', 'embarque') then raise exception 'Billet introuvable ou plus valable'; end if;
  select * into d from public.bus_departures where id = b.departure_id;
  if p_kind is null or p_kind not in ('aller', 'retour') then raise exception 'Choisissez le trajet vers la gare ou depuis la gare'; end if;
  if (case p_kind when 'aller' then d.origin else d.destination end) <> 'Abidjan' then raise exception 'Le VTC existe seulement à Abidjan pour le moment'; end if;
  if p_kind = 'aller' and d.status <> 'programme' then raise exception 'Cet autocar est déjà parti'; end if;
  select coalesce(c.station_zone, p_station) into v_station from public.bus_companies c where c.id = d.company_id;
  if p_zone = v_station then raise exception 'Vous êtes dans le même quartier que la gare : le VTC n''est pas utile'; end if;
  return query select d.id, case p_kind when 'aller' then p_zone else v_station end, case p_kind when 'aller' then v_station else p_zone end;
end;
$$;
create or replace function public.bus_ride_quote(p_booking uuid, p_kind text, p_zone text, p_station text default null) returns table (category vtc_category, price_fcfa int, distance_km numeric, minutes int, at timestamptz, pickup text, dropoff text)
language plpgsql stable security definer set search_path = public as $$
declare p record; v_at timestamptz; v_min int;
begin
  select * into p from public.bus_ride_path(p_booking, p_kind, p_zone, p_station);
  v_min := public.vtc_minutes(public.vtc_trip_km(p.pickup, p.dropoff, '{}'), 0);
  v_at := public.bus_ride_base(p.departure_id, p_kind) + public.bus_ride_gap(p_kind, v_min);
  if v_at < now() + interval '45 minutes' then raise exception 'Trop tard pour réserver ce VTC à l''avance : commandez une course maintenant depuis la page VTC'; end if;
  return query select q.category, q.price_fcfa, q.distance_km, q.minutes, v_at, p.pickup, p.dropoff from public.vtc_quote_trip(p.pickup, p.dropoff, '{}') q;
end;
$$;
create or replace function public.bus_ride_book(p_booking uuid, p_kind text, p_zone text, p_station text, p_category vtc_category) returns uuid
language plpgsql security definer set search_path = public as $$
declare q record; v_id uuid;
begin
  perform 1 from public.bus_bookings where id = p_booking and passenger_id = auth.uid() for update;
  if exists (select 1 from public.bus_rides x join public.vtc_rides r on r.id = x.ride_id where x.booking_id = p_booking and x.kind = p_kind and r.status in ('demande', 'acceptee', 'arrivee', 'en_cours')) then raise exception 'Vous avez déjà un VTC pour ce trajet'; end if;
  select * into q from public.bus_ride_quote(p_booking, p_kind, p_zone, p_station) limit 1;
  v_id := public.vtc_book(q.pickup, q.dropoff, p_category, '{}', q.at);
  insert into public.bus_rides (ride_id, booking_id, kind, gap) values (v_id, p_booking, p_kind, public.bus_ride_gap(p_kind, q.minutes));
  return v_id;
end;
$$;
create or replace function public.bus_ride_options(p_booking uuid) returns table (can_go boolean, can_back boolean, station_zone text, rides jsonb)
language sql stable security definer set search_path = public as $$
  select d.origin = 'Abidjan' and b.status = 'confirme' and d.status = 'programme' and d.departs_at + make_interval(mins => d.delay_min) > now() + interval '105 minutes',
         d.destination = 'Abidjan' and b.status in ('confirme', 'embarque') and d.arrives_at + make_interval(mins => d.delay_min) > now() + interval '25 minutes', c.station_zone,
         coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'kind', x.kind, 'status', r.status, 'launched', r.launched, 'at', r.scheduled_at, 'pickup', r.pickup, 'dropoff', r.dropoff, 'price', r.price_fcfa) order by r.scheduled_at)
                   from public.bus_rides x join public.vtc_rides r on r.id = x.ride_id where x.booking_id = b.id and r.status in ('demande', 'acceptee', 'arrivee', 'en_cours', 'terminee')), '[]')
  from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id join public.bus_companies c on c.id = d.company_id where b.id = p_booking and b.passenger_id = auth.uid()
$$;
-- L'autocar bouge ou le billet change : le VTC suit, tant que le chauffeur n'est pas parti.
create or replace function public.bus_rides_sync(p_booking uuid) returns void
language plpgsql security definer set search_path = public as $$
declare b public.bus_bookings; x record; v_at timestamptz; v_fee int; v_busy boolean; v_what text;
begin
  select * into b from public.bus_bookings where id = p_booking;
  for x in select r.*, k.kind, k.gap from public.bus_rides k join public.vtc_rides r on r.id = k.ride_id where k.booking_id = p_booking and r.status in ('demande', 'acceptee', 'arrivee') for update of r loop
    v_what := x.pickup || ' → ' || x.dropoff;
    if b.status in ('annule', 'annule_compagnie', 'no_show') then
      if x.launched then
        perform public.notif_send(b.passenger_id, 'vtc-autocar:' || x.id, 'Votre VTC est déjà en route', v_what || ' : annulez-le si vous n''en avez plus besoin', '/vtc', true);
      else
        -- Départ annulé par la compagnie : VTC remboursé en entier. Sinon, règles d'annulation habituelles du VTC.
        v_fee := case when b.status = 'annule_compagnie' or x.status = 'demande' or x.scheduled_at > now() + interval '2 hours' then 0 else 500 end;
        perform public.vtc_settle(x.id, x.price_fcfa - v_fee, 'annulee_passager');
        perform public.notif_send(b.passenger_id, 'vtc-autocar:' || x.id, 'VTC annulé avec votre billet', v_what || ' : ' || public.notif_fcfa(x.price_fcfa - v_fee) || ' rendus', '/vtc', true);
      end if;
      continue;
    end if;
    if (select (case x.kind when 'aller' then origin else destination end) from public.bus_departures where id = b.departure_id) <> 'Abidjan' then continue; end if;
    v_at := public.bus_ride_base(b.departure_id, x.kind) + x.gap;
    if v_at = x.scheduled_at then continue; end if;
    if x.launched then
      perform public.notif_send(b.passenger_id, 'vtc-autocar:' || x.id, 'Horaire de l''autocar modifié, VTC déjà en route', v_what || ' : appelez votre chauffeur', '/vtc', true);
      continue;
    end if;
    v_busy := x.driver_id is not null and exists (select 1 from public.vtc_rides o where o.id <> x.id and (o.driver_id = x.driver_id or o.vehicle_id = x.vehicle_id) and o.status in ('acceptee', 'arrivee', 'en_cours')
      and coalesce(o.scheduled_at, o.created_at) - interval '15 minutes' < v_at + make_interval(mins => public.vtc_minutes(x.distance_km, cardinality(x.stops)))
      and coalesce(o.scheduled_at, o.created_at) + make_interval(mins => public.vtc_minutes(o.distance_km, cardinality(o.stops)) + 15) > v_at);
    if v_busy then
      update public.vtc_rides set scheduled_at = v_at, status = 'demande', driver_id = null, vehicle_id = null, fleet_id = null, driver_share = null, reminded = false, updated_at = now() where id = x.id;
      perform public.notif_send(x.driver_id, 'vtc-autocar:' || x.id, 'Course programmée retirée', v_what || ' : l''autocar du passager change d''heure et vous avez une autre course à ce moment', '/vtc/chauffeur', true);
    else
      update public.vtc_rides set scheduled_at = v_at, reminded = false, updated_at = now() where id = x.id;
      perform public.notif_send(x.driver_id, 'vtc-autocar:' || x.id, 'Nouvelle heure : ' || public.notif_at(v_at), v_what || ' : l''autocar du passager change d''heure. Rendez la course si vous n''êtes pas libre', '/vtc/chauffeur', true);
    end if;
    perform public.notif_send(b.passenger_id, 'vtc-autocar:' || x.id, 'Votre VTC suit l''autocar : ' || public.notif_at(v_at), v_what, '/autocar/billets/' || p_booking, true);
  end loop;
end;
$$;
create or replace function public.bus_rides_follow() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  -- Un problème sur un VTC ne doit jamais bloquer la compagnie ni le voyageur.
  if tg_table_name = 'bus_bookings' then
    begin perform public.bus_rides_sync(new.id); exception when others then raise warning 'VTC non synchronisé (%) : %', new.id, sqlerrm; end;
  else
    for r in select distinct k.booking_id from public.bus_rides k join public.bus_bookings b on b.id = k.booking_id where b.departure_id = new.id and b.status in ('confirme', 'embarque') loop
      begin perform public.bus_rides_sync(r.booking_id); exception when others then raise warning 'VTC non synchronisé (%) : %', r.booking_id, sqlerrm; end;
    end loop;
  end if;
  return null;
end;
$$;
create trigger bus_rides_follow after update on public.bus_bookings for each row when (new.status is distinct from old.status or new.departure_id <> old.departure_id) execute function public.bus_rides_follow();
create trigger bus_rides_follow after update on public.bus_departures for each row when (new.departs_at <> old.departs_at or new.arrives_at <> old.arrives_at or new.delay_min <> old.delay_min) execute function public.bus_rides_follow();
-- Compte entreprise et code promo.
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.corp_run(text, jsonb)'::regprocedure);
  n := replace(d, E'  case p_service\n', E'  if p_service = ''vtc'' and a ? ''p_booking'' then\n    perform public.bus_ride_book((a->>''p_booking'')::uuid, a->>''p_kind'', a->>''p_zone'', a->>''p_station'', (a->>''p_category'')::vtc_category);\n    return;\n  end if;\n  case p_service\n');
  if n = d then raise exception 'corp_run : texte introuvable'; end if; execute n;
end $$;

-- ========================= FAVORIS =========================
create table public.favorites (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('personne', 'adresse')),
  name text not null,                    -- nom de la personne, ou « Maison », « Bureau »…
  phone text,
  city text, zone text, address text, landmark text,
  created_at timestamptz not null default now()
);
create unique index favorites_unique on public.favorites (profile_id, kind, lower(name), coalesce(phone, ''), lower(coalesce(address, '')));
alter table public.favorites enable row level security;
create policy favorites_own on public.favorites for select to authenticated using (profile_id = (select auth.uid()));
create or replace function public.fav_save(p_id uuid, p_kind text, p_name text, p_phone text default null, p_city text default null, p_zone text default null, p_address text default null, p_landmark text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_id uuid; v_name text := trim(coalesce(p_name, '')); v_phone text := nullif(regexp_replace(coalesce(p_phone, ''), '[ .-]', '', 'g'), ''); v_zone text := nullif(trim(coalesce(p_zone, '')), ''); v_address text := nullif(trim(coalesce(p_address, '')), '');
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if p_kind is null or p_kind not in ('personne', 'adresse') then raise exception 'Choisissez une personne ou une adresse'; end if;
  if length(v_name) not between 2 and 60 then raise exception 'Nom de 2 à 60 caractères'; end if;
  if v_phone is not null and v_phone !~ '^\+?[0-9]{8,15}$' then raise exception 'Numéro de téléphone invalide'; end if;
  if p_kind = 'personne' then p_city := null; v_zone := null; v_address := null; p_landmark := null;
  else
    v_phone := null;
    if not exists (select 1 from public.carpool_routes where p_city in (city_a, city_b)) then raise exception 'Ville non desservie'; end if;
    if v_zone is null or length(v_zone) > 60 or (p_city = 'Abidjan' and not exists (select 1 from public.vtc_zones where name = v_zone)) then raise exception 'Indiquez le quartier'; end if;
    if length(coalesce(v_address, '')) not between 5 and 200 then raise exception 'Adresse de 5 à 200 caractères'; end if;
  end if;
  if p_id is not null then
    update public.favorites set name = v_name, phone = v_phone, city = p_city, zone = v_zone, address = v_address, landmark = left(nullif(trim(coalesce(p_landmark, '')), ''), 200) where id = p_id and profile_id = v_uid and kind = p_kind returning id into v_id;
    if v_id is null then raise exception 'Favori introuvable'; end if;
    return v_id;
  end if;
  perform pg_advisory_xact_lock(hashtext('fav' || v_uid::text));
  if (select count(*) from public.favorites where profile_id = v_uid) >= 30 then raise exception 'Trente favoris au maximum : retirez-en un d''abord'; end if;
  insert into public.favorites (profile_id, kind, name, phone, city, zone, address, landmark) values (v_uid, p_kind, v_name, v_phone, p_city, v_zone, v_address, left(nullif(trim(coalesce(p_landmark, '')), ''), 200)) returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Ce favori est déjà enregistré';
end;
$$;
create or replace function public.fav_remove(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$ begin delete from public.favorites where id = p_id and profile_id = auth.uid(); if not found then raise exception 'Favori introuvable'; end if; end; $$;

-- ========================= COLIS : SIGNATURE =========================
create table public.colis_signatures (
  parcel_id uuid primary key references public.colis_parcels(id),
  name text not null,
  path text not null check (path ~ '^[ML0-9 ]+$' and length(path) between 12 and 12000),      -- tracé dans un cadre de 300 × 120, rien d'autre
  by_id uuid not null references public.profiles(id),
  signed_at timestamptz not null default now()
);
-- Remise contre le code, comme avant. La signature s'ajoute quand elle est faite : elle ne remplace pas le code.
create or replace function public.colis_deliver_signed(p_mode text, p_departure uuid, p_ref text, p_leg uuid, p_otp text, p_name text default null, p_path text default null) returns int
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_net int; v_path text := nullif(trim(coalesce(p_path, '')), '');
begin
  select case p_mode when 'domicile' then (select parcel_id from public.colis_legs where id = p_leg) else (select id from public.colis_parcels where ref = upper(trim(p_ref))) end into v_id;
  if v_path is not null then
    if length(trim(coalesce(p_name, ''))) not between 2 and 60 then raise exception 'Indiquez le nom de la personne qui signe'; end if;
    if v_path !~ '^[ML0-9 ]+$' or length(v_path) not between 12 and 12000 then raise exception 'Signature illisible : effacez-la et recommencez'; end if;
  end if;
  case p_mode when 'gare' then v_net := public.colis_deliver(p_departure, p_ref, p_otp); when 'domicile' then v_net := public.colis_leg_deliver(p_leg, p_otp); when 'relais' then perform public.colis_relay_deliver(p_ref, p_otp);
    else raise exception 'Remise inconnue'; end case;
  if v_path is not null then insert into public.colis_signatures (parcel_id, name, path, by_id) values (v_id, trim(p_name), v_path, auth.uid()); end if;
  return v_net;
end;
$$;
create or replace function public.colis_signature_list(p_parcels uuid[]) returns table (parcel_id uuid, name text, path text, signed_at timestamptz)
language sql stable security definer set search_path = public as $$
  select s.parcel_id, s.name, s.path, s.signed_at from public.colis_signatures s join public.colis_parcels c on c.id = s.parcel_id where s.parcel_id = any (p_parcels) and (c.sender_id = auth.uid() or public.is_moderator()) limit 100
$$;

-- ========================= LOCATION : RETRAIT ET RELEVÉ =========================
alter table public.rental_vehicles drop constraint rental_vehicles_plate_key;
create unique index rental_vehicles_plate_key on public.rental_vehicles (plate) where status <> 'retiree';          -- le véhicule peut être publié de nouveau, même par un nouveau propriétaire
do $$
declare d text; n text;
begin
  d := pg_get_functiondef((select oid from pg_proc where proname = 'rental_add_vehicle' and pronamespace = 'public'::regnamespace));
  n := replace(d, 'on conflict (plate) do update', 'on conflict (plate) where status <> ''retiree'' do update'); if n = d then raise exception 'rental_add_vehicle : texte introuvable'; end if; execute n;
  d := pg_get_functiondef((select oid from pg_proc where proname = 'rental_update_vehicle' and pronamespace = 'public'::regnamespace));
  n := replace(d, 'and owner_id = auth.uid()', 'and owner_id = auth.uid() and status <> ''retiree'''); if n = d then raise exception 'rental_update_vehicle : texte introuvable'; end if; execute n;
  d := pg_get_functiondef('public.rental_photo_right(uuid)'::regprocedure);
  n := replace(d, 'id = p_ref and owner_id = auth.uid()', 'id = p_ref and owner_id = auth.uid() and status <> ''retiree'''); if n = d then raise exception 'rental_photo_right : texte introuvable'; end if; execute n;
  d := pg_get_functiondef((select oid from pg_proc where proname = 'rental_decide_vehicle' and pronamespace = 'public'::regnamespace));
  n := replace(d, 'where id = p_vehicle returning', 'where id = p_vehicle and status <> ''retiree'' returning'); if n = d then raise exception 'rental_decide_vehicle : texte introuvable'; end if; execute n;
end $$;
drop trigger notif_update on public.rental_vehicles;                                                                       -- un retrait n'est pas un « véhicule à valider »
create trigger notif_update after update on public.rental_vehicles for each row when (new.status is distinct from old.status and new.status::text <> 'retiree') execute function public.notif_on_vehicle();
create or replace function public.rental_retire_vehicle(p_vehicle uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.rental_sweep();
  perform 1 from public.rental_vehicles where id = p_vehicle and owner_id = auth.uid() and status <> 'retiree' for update;
  if not found then raise exception 'Véhicule introuvable'; end if;
  if exists (select 1 from public.rental_bookings where vehicle_id = p_vehicle and status in ('demandee', 'acceptee', 'en_cours', 'litige')) then raise exception 'Une location est en cours ou à venir : terminez-la ou annulez-la avant de retirer l''annonce'; end if;
  update public.rental_vehicles set status = 'retiree', available = false, reason = null where id = p_vehicle;
end;
$$;
-- Toutes les locations closes d'un mois, avec ce que le loueur a reçu.
create or replace function public.rental_statement(p_month date) returns table (closed_at timestamptz, ref text, model text, plate text, start_date date, end_date date, days int, status text, rental_fcfa int, refund_fcfa int, commission_fcfa int, net_fcfa int, deposit_kept_fcfa int)
language sql stable security definer set search_path = public as $$
  select b.updated_at, b.ref, v.model, v.plate, b.start_date, b.end_date, b.end_date - b.start_date + 1, b.status::text, b.rental_fcfa, b.rental_refund_fcfa, b.commission_fcfa, b.owner_net_fcfa, b.deposit_kept_fcfa
  from public.rental_bookings b join public.rental_vehicles v on v.id = b.vehicle_id
  where b.owner_id = auth.uid() and b.status in ('terminee', 'annulee') and b.owner_net_fcfa + b.deposit_kept_fcfa > 0
    and b.updated_at >= date_trunc('month', p_month)::timestamp at time zone 'Africa/Abidjan' and b.updated_at < (date_trunc('month', p_month) + interval '1 month')::timestamp at time zone 'Africa/Abidjan' order by b.updated_at
$$;

-- ========================= DROITS =========================
alter table public.bus_rides enable row level security; alter table public.colis_signatures enable row level security;
revoke all on public.bus_rides, public.colis_signatures, public.favorites from anon, authenticated;
grant select on public.favorites to authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'bus\_ride%' or p.proname like 'bus\_station\_%' or p.proname like 'fav\_%'
      or p.proname in ('colis_deliver_signed', 'colis_signature_list', 'rental_retire_vehicle', 'rental_statement')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('bus_station_set', 'bus_station_get', 'bus_ride_quote', 'bus_ride_book', 'bus_ride_options', 'fav_save', 'fav_remove', 'colis_deliver_signed', 'colis_signature_list', 'rental_retire_vehicle', 'rental_statement') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
