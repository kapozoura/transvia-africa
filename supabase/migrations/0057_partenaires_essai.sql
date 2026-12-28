-- Lot 55 : pendant la période d'essai, les comptes fictifs répondent tout seuls aux vraies personnes.
-- Ils passent par les mêmes fonctions que tout le monde : mêmes contrôles, mêmes codes, même argent (fictif).
-- Rien ne se passe si les paiements ne sont plus « en essai », si le Fondateur coupe, ou une fois les comptes fictifs effacés.
alter table public.pay_config add column if not exists sim boolean not null default true, add column if not exists sim_at timestamptz, add column if not exists sim_done bigint not null default 0, add column if not exists sim_error text;

create or replace function public.sim_ids() returns uuid[]
language sql stable security definer set search_path = public as $$ select coalesce(array_agg(id), '{}') from auth.users where email like '%@essai.transvia.invalid' $$;
create or replace function public.sim_as(p_id uuid) returns void
language plpgsql set search_path = public as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true);
  perform set_config('request.jwt.claims', case when p_id is null then '' else jsonb_build_object('sub', p_id, 'role', 'authenticated')::text end, true);
end;
$$;

-- Tout ce qu'un compte fictif doit faire maintenant : qui, quoi. Une étape par minute et par demande.
create or replace function public.sim_todo(p_e uuid[]) returns table (who uuid, act text)
language sql stable security definer set search_path = public as $$
  -- VTC : un vrai chauffeur en ligne garde trois minutes d'avance.
  select d.profile_id, case when r.scheduled_at is null then format('select public.vtc_accept(%L)', r.id) else format('select public.vtc_accept_scheduled(%L, %L)', r.id, d.vehicle_id) end
    from public.vtc_rides r cross join lateral (select x.profile_id, x.vehicle_id from public.vtc_drivers x join public.vtc_vehicles v on v.id = x.vehicle_id where x.online and x.profile_id = any(p_e) and v.category = r.category and public.vtc_drive_error(x.profile_id, x.vehicle_id) is null
      and not exists (select 1 from public.vtc_rides o where o.driver_id = x.profile_id and o.launched and o.status in ('acceptee', 'arrivee', 'en_cours')) order by md5(r.id::text || x.profile_id) limit 1) d
    where r.status = 'demande' and r.passenger_id <> all(p_e) and r.created_at < now() - case when exists (select 1 from public.vtc_drivers x join public.vtc_vehicles v on v.id = x.vehicle_id where x.online and x.profile_id <> all(p_e) and x.profile_id <> r.passenger_id and v.category = r.category) then interval '3 minutes' else interval '20 seconds' end
  union all select r.driver_id, case
      when r.status = 'acceptee' and not r.launched then format('select public.vtc_launch(%L)', r.id)
      when r.status = 'acceptee' then format('select public.vtc_arrive(%L)', r.id)
      when r.status = 'arrivee' then format('select public.vtc_start(%L, %L)', r.id, r.pin)
      else format('select public.vtc_complete(%L)', r.id) end
    from public.vtc_rides r where r.driver_id = any(p_e) and r.passenger_id <> all(p_e) and case
      when r.status = 'acceptee' and not r.launched then r.scheduled_at < now() + interval '15 minutes'
      when r.status = 'acceptee' then r.updated_at < now() - interval '110 seconds' and coalesce(r.scheduled_at, now()) <= now() + interval '1 minute'
      when r.status = 'arrivee' then r.updated_at < now() - interval '50 seconds'
      when r.status = 'en_cours' then r.updated_at < now() - interval '230 seconds' else false end
  -- La voiture bouge sur la carte : elle arrive au point de départ, puis va vers l'arrivée.
  union all select r.driver_id, format('select public.vtc_here(%L, %s, %s, 20)', r.id, round((a.lat + (b.lat - a.lat) * k.k)::numeric, 5), round((a.lon + (b.lon - a.lon) * k.k)::numeric, 5))
    from public.vtc_rides r left join public.vtc_spots s on s.ride_id = r.id and s.side = 'depart' left join public.vtc_spots e on e.ride_id = r.id and e.side = 'arrivee' join public.vtc_zones p on p.name = r.pickup join public.vtc_zones q on q.name = r.dropoff
    cross join lateral (select case when r.status = 'en_cours' then coalesce(s.lat, p.lat) else coalesce(s.lat, p.lat) + 0.012 end lat, case when r.status = 'en_cours' then coalesce(s.lon, p.lon) else coalesce(s.lon, p.lon) + 0.009 end lon) a
    cross join lateral (select case when r.status = 'en_cours' then coalesce(e.lat, q.lat) else coalesce(s.lat, p.lat) end lat, case when r.status = 'en_cours' then coalesce(e.lon, q.lon) else coalesce(s.lon, p.lon) end lon) b
    cross join lateral (select case when r.status = 'arrivee' then 1 else least(1, extract(epoch from now() - r.updated_at) / case when r.status = 'en_cours' then 240 else 110 end) end k) k
    where r.driver_id = any(p_e) and r.passenger_id <> all(p_e) and r.launched and r.status in ('acceptee', 'arrivee', 'en_cours')
  -- Messages : un bonjour, puis une réponse à chaque question.
  union all select r.driver_id, format('select public.vtc_send(%L, %L)', r.id, 'Bonjour, ici votre chauffeur d''essai. Je suis en route.')
    from public.vtc_rides r where r.driver_id = any(p_e) and r.passenger_id <> all(p_e) and r.launched and r.status = 'acceptee' and not exists (select 1 from public.vtc_messages m where m.ride_id = r.id and m.driver_id = r.driver_id)
  union all select r.driver_id, format('select public.vtc_send(%L, %L)', r.id, 'Réponse automatique d''essai : message bien reçu.')
    from public.vtc_rides r join lateral (select m.from_driver from public.vtc_messages m where m.ride_id = r.id and m.driver_id = r.driver_id order by m.id desc limit 1) m on not m.from_driver
    where r.driver_id = any(p_e) and r.passenger_id <> all(p_e) and r.updated_at > now() - interval '1 day' and public.vtc_can_write(r)
  union all select t.driver_id, format('select public.carpool_send(%L, %L, %L)', t.id, m.passenger_id, 'Réponse automatique d''essai : message bien reçu.')
    from public.carpool_trips t join lateral (select distinct on (x.passenger_id) x.passenger_id, x.from_driver from public.carpool_messages x where x.trip_id = t.id order by x.passenger_id, x.id desc) m on not m.from_driver
    where t.driver_id = any(p_e) and m.passenger_id <> all(p_e) and t.status = 'ouvert' and t.departs_at > now()
  -- Covoiturage
  union all select t.driver_id, case when b.status = 'en_attente' then format('select public.carpool_decide_booking(%L, true)', b.id) else format('select public.carpool_board(%L, %L)', b.id, b.code) end
    from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id where t.driver_id = any(p_e) and b.passenger_id <> all(p_e) and t.status = 'ouvert'
      and ((b.status = 'en_attente' and b.created_at < now() - interval '50 seconds') or (b.status = 'confirmee' and b.boarded_at is null and t.departs_at between now() - interval '1 hour' and now() + interval '10 minutes'))
  union all select t.driver_id, format('select public.carpool_complete_trip(%L)', t.id)
    from public.carpool_trips t where t.driver_id = any(p_e) and t.status = 'ouvert' and t.departs_at < now() - interval '1 hour' and exists (select 1 from public.carpool_bookings b where b.trip_id = t.id and b.passenger_id <> all(p_e) and b.status = 'confirmee')
  -- Location
  union all select b.owner_id, case b.status when 'demandee' then format('select public.rental_accept(%L)', b.id) when 'acceptee' then format('select public.rental_handover(%L, %L, 45000, %L)', b.id, b.handover_code, 'Remise d''essai : bon état') else format('select public.rental_confirm_return(%L, %s, %L)', b.id, b.start_km + 120, 'Retour d''essai : bon état') end
    from public.rental_bookings b where b.owner_id = any(p_e) and b.renter_id <> all(p_e) and case b.status::text when 'demandee' then b.created_at < now() - interval '50 seconds' when 'acceptee' then b.start_date <= public.rental_today() and b.updated_at < now() - interval '2 minutes'
      when 'en_cours' then b.return_declared_at < now() - interval '50 seconds' or b.end_date < public.rental_today() else false end
  -- Fret : une réponse au prix du site, ou jusqu'à trois offres.
  union all select c.owner_id, case when m.offers_mode then format('select public.fret_offer(%L, %L, null, %s, %L)', m.id, c.id, least(floor(m.quote_fcfa * 1.3), round(m.quote_fcfa * (0.9 + 0.08 * o.n) / 100) * 100)::int, 'Offre d''essai') else format('select public.fret_accept(%L, %L, null)', m.id, c.id) end
    from public.fret_missions m cross join lateral (select count(*) n from public.fret_offers f where f.mission_id = m.id) o
    cross join lateral (select t.id, t.owner_id from public.fret_trucks t where t.owner_id = any(p_e) and t.truck_type = m.truck_type and not exists (select 1 from public.fret_offers f where f.mission_id = m.id and f.carrier_id = t.owner_id)
      and public.fret_drive_error(t.owner_id, t.owner_id, t.id) is null and public.fret_slot_error(t.id, t.owner_id, m.origin, m.destination, m.pickup_date, m.km, m.volume_m3, m.weight_kg) is null order by md5(m.id::text || t.id) limit 1) c
    where m.status = 'disponible' and m.shipper_id <> all(p_e) and m.created_at < now() - interval '50 seconds' and (not m.offers_mode or o.n < 3)
  union all select m.carrier_id, case m.status when 'acceptee' then format('select public.fret_start(%L, %s)', m.id, m.weight_kg) else format('select public.fret_deliver(%L, %L)', m.id, m.otp) end
    from public.fret_missions m where m.carrier_id = any(p_e) and m.shipper_id <> all(p_e) and case m.status::text when 'acceptee' then m.pickup_date <= public.doc_today() + 1 and m.updated_at < now() - interval '2 minutes' when 'en_cours' then m.updated_at < now() - interval '5 minutes' else false end
  -- Colis : coursier, point relais, gare.
  union all select k.profile_id, format('select public.colis_take(%L)', l.id)
    from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id cross join lateral (select x.profile_id from public.colis_couriers x cross join lateral public.colis_load(x.profile_id) q where x.online and x.city = l.city and x.profile_id = any(p_e) and q.kg + coalesce(c.verified_weight_kg, c.weight_kg) <= q.capacity order by q.kg, x.profile_id limit 1) k
    where l.status = 'disponible' and c.sender_id <> all(p_e) and l.updated_at < now() - interval '50 seconds' and coalesce(l.kept_until, now()) <= now()
  union all select l.courier_id, case when l.status = 'prise' then format('select public.colis_pick(%L, %L, %s)', l.id, c.sender_code, c.weight_kg) else format('select public.colis_leg_deliver(%L, %L)', l.id, c.otp) end
    from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id where l.courier_id = any(p_e) and c.sender_id <> all(p_e) and l.relay_id is null and l.updated_at < now() - interval '2 minutes'
      and ((l.kind = 'collecte' and l.status = 'prise') or (l.kind = 'livraison' and l.status = 'recupere'))
  union all select r.owner_id, format('select public.colis_relay_receive(%L, %s)', c.ref, c.weight_kg)
    from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id join public.colis_relays r on r.id = l.relay_id where r.owner_id = any(p_e) and c.sender_id <> all(p_e) and l.updated_at < now() - interval '2 minutes'
      and ((l.kind = 'collecte' and l.status = 'attente' and c.place = 'expediteur' and c.status = 'enregistre') or (l.kind = 'livraison' and l.status = 'recupere'))
  union all select c.holder_id, case when c.place = 'relais_depart' then format('select public.colis_hand_over(%L)', l.id) else format('select public.colis_relay_deliver(%L, %L)', c.ref, c.otp) end
    from public.colis_parcels c left join public.colis_legs l on l.parcel_id = c.id and l.kind = 'collecte' and l.status = 'prise' where c.holder_id = any(p_e) and c.sender_id <> all(p_e) and c.updated_at < now() - interval '1 minute' and ((c.place = 'relais_depart' and l.id is not null) or (c.place = 'relais_arrivee' and c.updated_at < now() - interval '5 minutes'))
  union all select k.owner_id, case when c.status = 'enregistre' then format('select public.colis_receive(%L, %L, %s)', d.id, c.ref, c.weight_kg) when c.arrival_state is null then format('select public.colis_check_arrival(%L, %L, ''bon'', ''A1'')', d.id, c.ref)
      when l.status = 'prise' then format('select public.colis_hand_over(%L)', l.id) else format('select public.colis_deliver(%L, %L, %L)', d.id, c.ref, c.otp) end
    from public.colis_parcels c join public.bus_departures d on d.id = c.departure_id join public.bus_companies k on k.id = d.company_id left join public.colis_legs l on l.parcel_id = c.id and l.status in ('attente', 'disponible', 'prise', 'recupere') and l.kind = case when c.status = 'enregistre' then 'collecte' else 'livraison' end
    where k.owner_id = any(p_e) and c.sender_id <> all(p_e) and c.updated_at < now() - interval '50 seconds' and ((c.status = 'enregistre' and d.status = 'programme' and (l.id is null and c.updated_at < now() - interval '2 minutes' or l.status = 'recupere' and l.updated_at < now() - interval '2 minutes'))
      or (c.status = 'arrive' and c.place = 'gare_arrivee' and (c.arrival_state is null or l.status = 'prise' or (l.id is null and c.updated_at < now() - interval '5 minutes'))))
  -- Autocar : embarquement, départ et arrivée à l'heure prévue.
  union all select k.owner_id, format('select public.bus_board(%L, %L)', d.id, b.ref)
    from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id join public.bus_companies k on k.id = d.company_id where k.owner_id = any(p_e) and b.passenger_id <> all(p_e) and b.status = 'confirme' and d.status = 'programme' and d.departs_at < now() + interval '15 minutes'
  union all select k.owner_id, case d.status when 'programme' then format('select public.bus_start_departure(%L)', d.id) else format('select public.bus_complete_departure(%L)', d.id) end
    from public.bus_departures d join public.bus_companies k on k.id = d.company_id where k.owner_id = any(p_e) and ((d.status = 'programme' and d.departs_at + make_interval(mins => d.delay_min) <= now()) or (d.status = 'en_route' and d.arrives_at + make_interval(mins => d.delay_min) <= now()))
      and (exists (select 1 from public.bus_bookings b where b.departure_id = d.id and b.passenger_id <> all(p_e) and b.status in ('confirme', 'embarque')) or exists (select 1 from public.colis_parcels c where c.departure_id = d.id and c.sender_id <> all(p_e) and c.status in ('depose', 'en_transit')))
  -- Un vrai chauffeur VTC attend en ligne : un client fictif l'appelle (la demande expire au bout de dix minutes).
  union all select w.id, format('select public.vtc_book(%L, %L, %L)', coalesce((select z.name from public.vtc_zones z where z.name = x.zone), 'Cocody'), case when x.zone = 'Plateau' then 'Cocody' else 'Plateau' end, v.category)
    from public.vtc_drivers x join public.vtc_vehicles v on v.id = x.vehicle_id cross join lateral (select p.profile_id id from public.wallets p where p.profile_id = any(p_e) and p.balance_fcfa > 30000 and not exists (select 1 from public.vtc_rides o where o.passenger_id = p.profile_id and o.scheduled_at is null and o.status in ('demande', 'acceptee', 'arrivee', 'en_cours')) order by md5(x.profile_id::text || p.profile_id || date_trunc('hour', now())) limit 1) w
    where x.online and x.profile_id <> all(p_e) and public.vtc_drive_error(x.profile_id, x.vehicle_id) is null and not exists (select 1 from public.vtc_rides o where o.driver_id = x.profile_id and o.launched and o.status in ('acceptee', 'arrivee', 'en_cours'))
      and not exists (select 1 from public.vtc_rides o where o.status = 'demande' and o.scheduled_at is null and o.category = v.category)
$$;

-- Un vrai partenaire sert un client fictif : personne ne peut lui dire le code, le site le lui donne.
create or replace function public.sim_codes(p_e uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare z record; n int := 0;
begin
  for z in
    select x.* from (
      select r.driver_id who, r.id, r.pin code, r.ref what, '/vtc/chauffeur' link from public.vtc_rides r where r.passenger_id = any(p_e) and r.status = 'arrivee'
      union all select m.driver_id, m.id, m.otp, m.ref, public.fret_home(m.driver_id) from public.fret_missions m where m.shipper_id = any(p_e) and m.status = 'en_cours'
      union all select b.owner_id, b.id, b.handover_code, b.ref, '/location/loueur' from public.rental_bookings b where b.renter_id = any(p_e) and b.status = 'acceptee' and b.start_date <= public.rental_today()
      union all select t.driver_id, b.id, b.code, t.origin || ' → ' || t.destination, '/covoiturage/conducteur' from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id where b.passenger_id = any(p_e) and b.status = 'confirmee' and b.boarded_at is null and t.status = 'ouvert' and t.departs_at < now() + interval '2 hours'
      union all select l.courier_id, l.id, case l.kind when 'collecte' then c.sender_code else c.otp end, c.ref, '/colis/coursier' from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id where c.sender_id = any(p_e) and l.relay_id is null and ((l.kind = 'collecte' and l.status = 'prise') or (l.kind = 'livraison' and l.status = 'recupere'))
    ) x where x.who is not null and x.who <> all(p_e) and x.code is not null and not exists (select 1 from public.notifications o where o.profile_id = x.who and o.topic = 'code-essai:' || x.id)
  loop
    perform public.notif_send(z.who, 'code-essai:' || z.id, 'Client d''essai : son code est ' || z.code, z.what || '. Ce client est fictif : le site vous donne son code', z.link); n := n + 1;
  end loop;
  return n;
end;
$$;

-- Les départs et trajets fictifs se renouvellent : ceux d'il y a sept jours sont reproposés, huit jours à l'avance.
create or replace function public.sim_refill(p_e uuid[]) returns int
language plpgsql security definer set search_path = public as $$
declare n int; m int;
begin
  insert into public.bus_departures (company_id, vehicle_id, driver_id, origin, destination, departs_at, arrives_at, price_fcfa)
    select d.company_id, d.vehicle_id, d.driver_id, d.origin, d.destination, d.departs_at + interval '7 days', d.arrives_at + interval '7 days', d.price_fcfa from public.bus_departures d join public.bus_companies k on k.id = d.company_id
    where k.owner_id = any(p_e) and d.status <> 'annule' and d.departs_at + interval '7 days' between now() + interval '1 day' and now() + interval '8 days'
      and not exists (select 1 from public.bus_departures x where x.departs_at < d.arrives_at + interval '7 days' and x.arrives_at > d.departs_at + interval '7 days' and x.status <> 'annule' and (x.vehicle_id = d.vehicle_id or x.driver_id = d.driver_id));
  get diagnostics n = row_count;
  insert into public.carpool_trips select (jsonb_populate_record(t, jsonb_build_object('id', gen_random_uuid(), 'departs_at', t.departs_at + interval '7 days', 'status', 'ouvert', 'created_at', now()))).* from public.carpool_trips t
    where t.driver_id = any(p_e) and t.status <> 'annule' and t.departs_at + interval '7 days' between now() + interval '1 day' and now() + interval '8 days'
      and not exists (select 1 from public.carpool_trips x where x.driver_id = t.driver_id and x.departs_at = t.departs_at + interval '7 days');
  get diagnostics m = row_count;
  return n + m;
end;
$$;

create or replace function public.sim_run() returns int
language plpgsql security definer set search_path = public as $$
declare e uuid[]; t record; n int := 0; v_err text;
begin
  if not exists (select 1 from public.pay_config where mode = 'essai' and sim) then return 0; end if;
  if not pg_try_advisory_xact_lock(hashtext('partenaires-essai')) then return 0; end if;
  e := public.sim_ids();
  if cardinality(e) = 0 then return 0; end if;
  for t in select * from public.sim_todo(e) limit 200 loop
    begin
      perform public.sim_as(t.who); execute t.act; n := n + 1;
    exception when others then v_err := left(split_part(t.act, '(', 1) || ' : ' || sqlerrm, 300);   -- une demande bloquée n'arrête pas les autres
    end;
  end loop;
  perform public.sim_as(null);
  begin
    n := n + public.sim_codes(e) + case when extract(minute from now())::int % 30 = 0 then public.sim_refill(e) else 0 end;
  exception when others then v_err := left('codes : ' || sqlerrm, 300);
  end;
  update public.pay_config set sim_at = now(), sim_done = sim_done + n, sim_error = case when v_err is not null then to_char(now(), 'DD/MM HH24:MI') || ' ' || replace(v_err, 'select public.', '') else sim_error end;
  return n;
end;
$$;

-- Bouton du Fondateur, et indication pour les testeurs.
create or replace function public.sim_set(p_on boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['fondateur']);
  update public.pay_config set sim = coalesce(p_on, false);
  perform public.log_admin('partenaires d''essai', null, case when p_on then 'répondent seuls' else 'coupés' end);
end;
$$;
create or replace function public.sim_state() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'fondateur']);
  return (select jsonb_build_object('on', sim, 'mode', mode, 'at', sim_at, 'done', sim_done, 'error', sim_error, 'accounts', cardinality(public.sim_ids())) from public.pay_config);
end;
$$;

do $$
declare f record; e uuid[] := public.sim_ids(); i int;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('sim_ids', 'sim_as', 'sim_todo', 'sim_codes', 'sim_refill', 'sim_run', 'sim_set', 'sim_state') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('sim_set', 'sim_state') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
  -- Les véhicules fictifs couvrent toutes les catégories, sinon une partie des demandes resterait sans réponse.
  for f in select v.id, row_number() over (order by v.id) n from public.vtc_vehicles v where v.owner_id = any(e) and v.category = 'standard' and not exists (select 1 from public.vtc_rides r where r.vehicle_id = v.id and r.status in ('acceptee', 'arrivee', 'en_cours')) loop
    if f.n <= 8 then update public.vtc_vehicles set category = (array['eco', 'confort', 'premium', 'xl', 'pmr', 'eco', 'confort', 'xl'])[f.n]::public.vtc_category, seats = case when f.n in (4, 8) then 7 else seats end where id = f.id; end if;
  end loop;
  insert into public.fret_trucks (owner_id, plate, model, truck_type, volume_m3, payload_kg, approved)
    select o.owner_id, 'ES-5' || row_number() over () || '-LO', k.model || ' (essai)', k.kind::public.fret_truck_type, k.vol, k.kg, true
    from (values ('semi', 'Semi-remorque Volvo', 80, 30000), ('citerne', 'Citerne Renault', 30, 28000), ('grue', 'Camion-grue Iveco', 25, 15000), ('curage', 'Camion de curage MAN', 12, 14000), ('porte_char', 'Porte-char Mercedes', 60, 40000)) k(kind, model, vol, kg)
    cross join (select owner_id from (select distinct t.owner_id from public.fret_trucks t where t.owner_id = any(e)) t where public.fret_role_error(t.owner_id, array['chauffeur_fret'], 'non') is null order by owner_id limit 3) o
    where not exists (select 1 from public.fret_trucks x where x.plate like 'ES-5%-LO');
  if exists (select 1 from pg_extension where extname = 'pg_cron') then execute $c$select cron.schedule('transvia-partenaires-essai', '* * * * *', 'select public.sim_run()')$c$; end if;
end $$;
