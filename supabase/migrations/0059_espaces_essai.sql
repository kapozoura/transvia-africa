-- Lot 57 : espaces partenaires d'essai. Un testeur ouvre un métier en un clic, sans papier, et ne sert que des clients fictifs.
-- Tout ce qui est créé ici est noté dans test_spaces et disparaît avec les comptes fictifs.
-- Volontairement sans clé vers profiles : l'outil d'effacement n'a pas à connaître cette table, space_end() la vide ensuite.
create table public.test_spaces (
  id bigint generated always as identity primary key,
  profile_id uuid not null,
  role public.transvia_role not null,
  object_id uuid,
  opened_at timestamptz not null default now(),
  closed_at timestamptz
);
create unique index test_spaces_open_idx on public.test_spaces (profile_id, role) where closed_at is null;
alter table public.test_spaces enable row level security;
revoke all on public.test_spaces from anon, authenticated;

create or replace function public.space_is(p_uid uuid, p_role public.transvia_role) returns boolean
language sql stable security definer set search_path = public as $$ select exists (select 1 from public.test_spaces where profile_id = p_uid and role = p_role and closed_at is null) $$;

create or replace function public.space_open(p_role public.transvia_role) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_id uuid; v_plate text := 'TE-' || upper(substr(md5(gen_random_uuid()::text), 1, 5)) || '-SI';
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.pay_config where mode = 'essai') or cardinality(public.sim_ids()) = 0 then raise exception 'La période d''essai est terminée'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if p_role is null or p_role not in ('chauffeur_vtc', 'coursier', 'loueur', 'chauffeur_fret', 'conducteur_covoiturage') then raise exception 'Ce métier ne s''essaie pas en un clic'; end if;
  perform pg_advisory_xact_lock(hashtext('espace' || v_uid::text));
  if exists (select 1 from public.profile_roles where profile_id = v_uid and role = p_role) then raise exception 'Vous avez déjà ce métier, ou une demande en cours'; end if;
  insert into public.profile_roles (profile_id, role, status, decided_at) values (v_uid, p_role, 'actif', now());
  if p_role = 'chauffeur_vtc' then insert into public.vtc_vehicles (owner_id, plate, model, category, seats, approved) values (v_uid, v_plate, 'Toyota Yaris (essai)', 'standard', 4, true) returning id into v_id;
  elsif p_role = 'chauffeur_fret' then insert into public.fret_trucks (owner_id, plate, model, truck_type, volume_m3, payload_kg, approved) values (v_uid, v_plate, 'Camion plateau (essai)', 'plateau', 40, 20000, true) returning id into v_id;
  elsif p_role = 'loueur' then insert into public.rental_vehicles (owner_id, kind, plate, model, city, area, description, price_day_fcfa, deposit_fcfa, status) values (v_uid, 'voiture', v_plate, 'Toyota Corolla (essai)', 'Abidjan', 'Cocody', 'Annonce d''un testeur (essai)', 25000, 50000, 'publiee') returning id into v_id;
  elsif p_role = 'conducteur_covoiturage' then insert into public.carpool_vehicles (owner_id, plate, model, color, year, seats, approved) values (v_uid, v_plate, 'Toyota Corolla (essai)', 'Gris', 2020, 4, true) returning id into v_id;
  else insert into public.colis_couriers (profile_id, city, zone, vehicle, plate, online) values (v_uid, 'Abidjan', 'Cocody', 'moto', v_plate, true) on conflict (profile_id) do nothing;
  end if;
  insert into public.test_spaces (profile_id, role, object_id) values (v_uid, p_role, v_id);
  delete from public.notifications where created_at = now() and title in ('Véhicule à valider', 'Annonce à valider') and body like '%' || v_plate || '%';   -- rien à contrôler pour l'équipe
end;
$$;

-- Retire un objet d'essai ; s'il a déjà servi, il reste mais ne peut plus servir.
create or replace function public.space_drop(s public.test_spaces) returns void
language plpgsql security definer set search_path = public as $$
begin
  if s.role = 'chauffeur_vtc' then
    delete from public.vtc_drivers where profile_id = s.profile_id and vehicle_id = s.object_id;
    begin delete from public.vtc_vehicles where id = s.object_id; exception when foreign_key_violation then update public.vtc_vehicles set approved = false, paused = true where id = s.object_id; end;
  elsif s.role = 'chauffeur_fret' then
    begin delete from public.fret_trucks where id = s.object_id; exception when foreign_key_violation then update public.fret_trucks set approved = false, paused = true where id = s.object_id; end;
  elsif s.role = 'loueur' then
    begin delete from public.rental_vehicles where id = s.object_id; exception when foreign_key_violation then update public.rental_vehicles set status = 'retiree', available = false where id = s.object_id; end;
  elsif s.role = 'conducteur_covoiturage' then
    begin delete from public.carpool_vehicles where id = s.object_id; exception when foreign_key_violation then update public.carpool_vehicles set approved = false, active = false where id = s.object_id; end;
  end if;
end;
$$;
create or replace function public.space_close(p_role public.transvia_role) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); s public.test_spaces;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  perform pg_advisory_xact_lock(hashtext('espace' || v_uid::text));
  select * into s from public.test_spaces where profile_id = v_uid and role = p_role and closed_at is null for update;
  if not found then raise exception 'Cet espace d''essai n''est pas ouvert'; end if;
  if (p_role = 'chauffeur_vtc' and exists (select 1 from public.vtc_rides where driver_id = v_uid and status in ('acceptee', 'arrivee', 'en_cours')))
    or (p_role = 'chauffeur_fret' and exists (select 1 from public.fret_missions where v_uid in (carrier_id, driver_id) and status in ('acceptee', 'en_cours')))
    or (p_role = 'loueur' and exists (select 1 from public.rental_bookings where owner_id = v_uid and status in ('demandee', 'acceptee', 'en_cours', 'litige')))
    or (p_role = 'conducteur_covoiturage' and exists (select 1 from public.carpool_trips where driver_id = v_uid and status = 'ouvert'))
    or (p_role = 'coursier' and exists (select 1 from public.colis_legs where courier_id = v_uid and status in ('prise', 'recupere', 'retour'))) then raise exception 'Terminez ou annulez d''abord ce qui est en cours'; end if;
  if p_role = 'chauffeur_fret' then update public.fret_offers set status = 'retiree', updated_at = now() where carrier_id = v_uid and status = 'envoyee'; end if;
  if p_role = 'coursier' then delete from public.colis_couriers where profile_id = v_uid; end if;
  perform public.space_drop(s);
  delete from public.profile_roles where profile_id = v_uid and role = p_role;
  update public.test_spaces set closed_at = now() where id = s.id;
end;
$$;
-- Plus aucun compte fictif : tous les espaces d'essai partent avec leurs véhicules.
create or replace function public.space_end() returns int
language plpgsql security definer set search_path = public as $$
declare s public.test_spaces; n int := 0;
begin
  if cardinality(public.sim_ids()) > 0 then return 0; end if;
  for s in select * from public.test_spaces loop
    if s.closed_at is null and s.role = 'coursier' then delete from public.colis_couriers where profile_id = s.profile_id; end if;
    perform public.space_drop(s);
    if s.closed_at is null then delete from public.profile_roles where profile_id = s.profile_id and role = s.role; end if;
    delete from public.test_spaces where id = s.id; n := n + 1;
  end loop;
  return n;
end;
$$;
create or replace function public.space_mine() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('open', coalesce((select jsonb_agg(role) from public.test_spaces where profile_id = auth.uid() and closed_at is null), '[]'),
    'taken', coalesce((select jsonb_agg(r.role) from public.profile_roles r where r.profile_id = auth.uid() and not public.space_is(r.profile_id, r.role)), '[]'))
$$;

-- La règle de sécurité : jamais de vraie personne servie par un espace d'essai.
create or replace function public.space_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_who uuid[]; v_client uuid; v_role public.transvia_role;
begin
  if tg_table_name = 'vtc_rides' then v_who := array[new.driver_id]; v_client := new.passenger_id; v_role := 'chauffeur_vtc';
  elsif tg_table_name = 'fret_missions' then v_who := array[new.carrier_id, new.driver_id]; v_client := new.shipper_id; v_role := 'chauffeur_fret';
  elsif tg_table_name = 'fret_offers' then v_who := array[new.carrier_id, new.driver_id]; select shipper_id into v_client from public.fret_missions where id = new.mission_id; v_role := 'chauffeur_fret';
  elsif tg_table_name = 'rental_bookings' then v_who := array[new.owner_id]; v_client := new.renter_id; v_role := 'loueur';
  elsif tg_table_name = 'colis_legs' then v_who := array[new.courier_id]; select sender_id into v_client from public.colis_parcels where id = new.parcel_id; v_role := 'coursier';
  else select array[driver_id] into v_who from public.carpool_trips where id = new.trip_id; v_client := new.passenger_id; v_role := 'conducteur_covoiturage';
  end if;
  if exists (select 1 from public.test_spaces where profile_id = any(v_who) and role = v_role and closed_at is null) and v_client <> all(public.sim_ids()) then
    raise exception 'Espace d''essai : seulement avec des clients fictifs';
  end if;
  return new;
end;
$$;
create trigger space_guard before update of driver_id on public.vtc_rides for each row when (new.driver_id is not null and new.driver_id is distinct from old.driver_id) execute function public.space_guard();
create trigger space_guard before update of carrier_id, driver_id on public.fret_missions for each row when (new.carrier_id is not null and (new.carrier_id is distinct from old.carrier_id or new.driver_id is distinct from old.driver_id)) execute function public.space_guard();
create trigger space_guard before insert on public.fret_offers for each row execute function public.space_guard();
create trigger space_guard before insert on public.rental_bookings for each row execute function public.space_guard();
create trigger space_guard before insert on public.carpool_bookings for each row execute function public.space_guard();
create trigger space_guard before update of courier_id on public.colis_legs for each row when (new.courier_id is not null and new.courier_id is distinct from old.courier_id) execute function public.space_guard();

-- Les clients fictifs viennent d'eux-mêmes. (Pour le VTC, sim_todo le fait déjà.)
create or replace function public.sim_clients(p_e uuid[]) returns table (who uuid, act text)
language sql stable security definer set search_path = public as $$
  with s as materialized (select * from public.test_spaces where closed_at is null),
  c as materialized (select p.profile_id id from public.wallets p join public.profiles x on x.id = p.profile_id and x.status = 'actif' and x.id_verified where p.profile_id = any(p_e) and p.balance_fcfa > 200000)
  -- Coursier : un colis à collecter dans sa ville.
  select w.id, format('select public.colis_send(%L, %L, %L, 2, %L, %L, %L, 5000, true, %L::jsonb, null)', d.id, 'Client fictif (essai)', '0700000000', 'petit', 'standard', 'standard', jsonb_build_object('mode', 'domicile', 'zone', k.zone, 'address', 'Rue des Jardins 5 (essai)', 'date', d.day, 'hour', d.hour))
    from s join public.colis_couriers k on k.profile_id = s.profile_id and k.online
    cross join lateral (select x.id, g.day::date::text as day, h.h::text as hour from public.bus_departures x join public.bus_companies b on b.id = x.company_id and b.owner_id = any(p_e) cross join generate_series(public.doc_today(), public.doc_today() + 3, interval '1 day') g(day) cross join unnest(array[8, 10, 12, 14, 16, 18]) h(h)
      where x.origin = k.city and x.status = 'programme' and x.sales_open and public.colis_slot(g.day::date, h.h) > now() and public.colis_slot(g.day::date, h.h) + interval '4 hours' < x.departs_at order by g.day, h.h, x.departs_at limit 1) d
    cross join lateral (select id from c order by md5(k.profile_id::text || c.id || date_trunc('hour', now())) limit 1) w
    where s.role = 'coursier' and not exists (select 1 from public.colis_legs l where l.courier_id = s.profile_id and l.status in ('prise', 'recupere', 'retour'))
      and not exists (select 1 from public.colis_legs l join public.colis_parcels p on p.id = l.parcel_id join public.bus_departures x on x.id = p.departure_id where l.status = 'disponible' and l.city = k.city and p.sender_id = any(p_e) and l.kind = 'collecte' and l.relay_id is null and coalesce(l.kept_until, now()) <= now() and x.status = 'programme' and x.departs_at > now() + interval '90 minutes')
  -- La gare fictive reçoit ou remet le colis d'un coursier testeur.
  union all select b.owner_id, case when l.kind = 'collecte' then format('select public.colis_receive(%L, %L, %s)', d.id, p.ref, p.weight_kg) else format('select public.colis_hand_over(%L)', l.id) end
    from public.colis_legs l join public.colis_parcels p on p.id = l.parcel_id join public.bus_departures d on d.id = p.departure_id join public.bus_companies b on b.id = d.company_id
    where b.owner_id = any(p_e) and p.sender_id = any(p_e) and l.courier_id <> all(p_e) and ((l.kind = 'collecte' and l.status = 'recupere' and l.updated_at < now() - interval '90 seconds' and d.status = 'programme') or (l.kind = 'livraison' and l.status = 'prise' and p.place = 'gare_arrivee'))
  -- Loueur : une demande pour aujourd'hui, puis le retour cinq minutes après la remise.
  union all select w.id, format('select public.rental_request(%L, %L, %L, false, %L, true, %s)', v.id, public.rental_today(), public.rental_today(), 'CI000000', v.price_day_fcfa + v.deposit_fcfa)
    from s join public.rental_vehicles v on v.id = s.object_id and v.status = 'publiee' and v.available and v.self_drive cross join lateral (select id from c order by md5(v.id::text || c.id || date_trunc('hour', now())) limit 1) w
    where s.role = 'loueur' and v.price_day_fcfa + v.deposit_fcfa < 200000 and not public.rental_is_busy(v.id, public.rental_today(), public.rental_today()) and not exists (select 1 from public.rental_bookings b where b.vehicle_id = v.id and b.created_at > now() - interval '30 minutes')
  union all select b.renter_id, format('select public.rental_declare_return(%L)', b.id)
    from public.rental_bookings b join s on s.profile_id = b.owner_id and s.role = 'loueur' where b.renter_id = any(p_e) and b.status = 'en_cours' and b.return_declared_at is null and b.updated_at < now() - interval '5 minutes'
  -- Camion : une mission pour aujourd'hui, et une réponse aux offres.
  union all select w.id, format('select public.fret_create(%L, %L, %L, %L, %L, %L, %L, %L, 3000, 8, %L, %L, null, false)', 'Abidjan', 'Bouaké', 'Rue 12, Treichville (essai)', 'Quartier Commerce (essai)', public.doc_today(), (enum_range(null::public.fret_cargo_type))[1], t.truck_type, 'Sacs de riz (essai)', 'Client fictif', '0700000000')
    from s join public.fret_trucks t on t.id = s.object_id and not t.paused cross join lateral (select id from c order by md5(t.id::text || c.id || date_trunc('hour', now())) limit 1) w
    where s.role = 'chauffeur_fret' and not exists (select 1 from public.fret_missions m where m.carrier_id = s.profile_id and (m.status in ('acceptee', 'en_cours') or m.created_at > now() - interval '10 minutes'))
      and not exists (select 1 from public.fret_missions m where m.status = 'disponible' and m.truck_type = t.truck_type and m.shipper_id = any(p_e) and not m.offers_mode and m.pickup_date between public.doc_today() and public.doc_today() + 1)
  union all select m.shipper_id, format('select public.fret_choose(%L)', o.id)
    from public.fret_offers o join s on s.profile_id = o.carrier_id and s.role = 'chauffeur_fret' join public.fret_missions m on m.id = o.mission_id where o.status = 'envoyee' and m.status = 'disponible' and m.shipper_id = any(p_e) and o.updated_at < now() - interval '1 minute'
  -- Covoiturage : deux passagers par trajet publié.
  union all select w.id, format('select public.carpool_book(%L, 1)', t.id)
    from s join public.carpool_trips t on t.driver_id = s.profile_id and t.status = 'ouvert' and t.departs_at > now() and t.created_at < now() - interval '50 seconds' and not t.women_only and t.circle_id is null
    cross join lateral (select count(*) filter (where b.status in ('en_attente', 'confirmee')) n, coalesce(sum(b.seats) filter (where b.status in ('en_attente', 'confirmee')), 0) taken, count(*) tous from public.carpool_bookings b where b.trip_id = t.id) q
    cross join lateral (select id from c where not exists (select 1 from public.carpool_bookings b where b.trip_id = t.id and b.passenger_id = c.id) order by md5(t.id::text || c.id) limit 1) w
    where s.role = 'conducteur_covoiturage' and q.n < 2 and q.taken < t.seats_total and q.tous < 4
$$;

do $$
declare d text; n text; f record;
begin
  d := pg_get_functiondef('public.sim_run()'::regprocedure);
  n := replace(replace(d, 'if not exists (select 1 from public.pay_config where mode = ''essai'' and sim)', 'if cardinality(public.sim_ids()) = 0 then return public.space_end(); end if;
  if not exists (select 1 from public.pay_config where mode = ''essai'' and sim)'), 'select * from public.sim_todo(e) limit 200', 'select * from public.sim_todo(e) union all select * from public.sim_clients(e) limit 200');
  if n not like '%space_end%' or n not like '%sim_clients%' then raise exception 'Lot 57 : sim_run n''a pas été corrigée'; end if; execute n;
  -- Un chauffeur testeur ne retarde pas la réponse aux vrais clients.
  d := pg_get_functiondef('public.sim_todo(uuid[])'::regprocedure);
  n := replace(d, 'x.profile_id <> r.passenger_id and v.category = r.category', 'x.profile_id <> r.passenger_id and not public.space_is(x.profile_id, ''chauffeur_vtc'') and v.category = r.category');
  n := replace(n, 'o.status = ''demande'' and o.scheduled_at is null and o.category = v.category', 'o.status = ''demande'' and o.scheduled_at is null and o.category = v.category and o.passenger_id = any(p_e) and o.created_at > now() - interval ''9 minutes''');
  if n not like '%space_is%' or n not like '%v.category and o.passenger_id = any(p_e)%' then raise exception 'Lot 57 : sim_todo n''a pas été corrigée'; end if; execute n;
  -- Un espace d'essai ne voit ni les demandes ni les adresses des vraies personnes.
  d := pg_get_functiondef('public.vtc_open_requests()'::regprocedure); n := replace(d, 'r.passenger_id <> auth.uid()', 'r.passenger_id <> auth.uid() and (not public.space_is(auth.uid(), ''chauffeur_vtc'') or r.passenger_id = any(public.sim_ids()))');
  if n = d then raise exception 'Lot 57 : vtc_open_requests'; end if; execute n;
  d := pg_get_functiondef('public.vtc_open_scheduled()'::regprocedure); n := replace(d, 'r.passenger_id <> auth.uid()', 'r.passenger_id <> auth.uid() and (not public.space_is(auth.uid(), ''chauffeur_vtc'') or r.passenger_id = any(public.sim_ids()))');
  if n = d then raise exception 'Lot 57 : vtc_open_scheduled'; end if; execute n;
  d := pg_get_functiondef('public.colis_missions()'::regprocedure); n := replace(d, 'c.sender_id <> auth.uid()', 'c.sender_id <> auth.uid() and (not public.space_is(auth.uid(), ''coursier'') or c.sender_id = any(public.sim_ids()))');
  if n = d then raise exception 'Lot 57 : colis_missions'; end if; execute n;
  d := pg_get_functiondef('public.fret_open_missions()'::regprocedure); n := replace(d, 'auth.uid() not in (m.shipper_id, m.payer_id)', 'auth.uid() not in (m.shipper_id, m.payer_id) and (not public.space_is(auth.uid(), ''chauffeur_fret'') or m.shipper_id = any(public.sim_ids()))');
  if n = d then raise exception 'Lot 57 : fret_open_missions'; end if; execute n;
  -- L'équipe n'a pas à aider un espace d'essai comme un vrai dossier.
  d := pg_get_functiondef('public.partner_board()'::regprocedure);
  n := replace(d, 'where not s.fini', 'where not s.fini and not public.space_is(x.pid, x.role)');
  if n = d then raise exception 'Lot 57 : partner_board n''a pas été corrigée'; end if; execute n;
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('space_is', 'space_open', 'space_drop', 'space_close', 'space_end', 'space_mine', 'space_guard', 'sim_clients') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('space_open', 'space_close', 'space_mine') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
