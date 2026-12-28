-- Lot 58 : espace d'essai « Compagnie d'autocar ». Une compagnie voit son futur espace en un clic : départs, voyageurs, colis et avis fictifs.
-- Ses départs restent invisibles pour tout le monde, et aucune vraie personne ne peut y acheter un billet ou y envoyer un colis.

-- Le métier « compagnie » s'ajoute aux espaces d'essai. Les cinq autres gardent la fonction du lot 57, renommée.
alter function public.space_open(public.transvia_role) rename to space_open_solo;
create or replace function public.space_open(p_role public.transvia_role) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_claims text := current_setting('request.jwt.claims', true); v_sub text := current_setting('request.jwt.claim.sub', true); c uuid; v1 uuid; v2 uuid; d uuid[]; x uuid; e uuid[]; i int; k int := 0; t timestamptz; v_code text := upper(substr(md5(gen_random_uuid()::text), 1, 5));
  noms text[] := array['Awa Koné', 'Yao Kouassi', 'Fatou Bamba', 'Koffi N''Guessan', 'Mariam Traoré', 'Serge Aka', 'Aminata Diallo', 'Jean Kouamé', 'Rokia Touré', 'Paul Gnahoré', 'Salimata Cissé', 'Marc Ehouman'];
begin
  if p_role is distinct from 'compagnie' then perform public.space_open_solo(p_role); return; end if;
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.pay_config where mode = 'essai') or cardinality(public.sim_ids()) = 0 then raise exception 'La période d''essai est terminée'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  perform pg_advisory_xact_lock(hashtext('espace' || v_uid::text));
  if exists (select 1 from public.profile_roles where profile_id = v_uid and role = 'compagnie') or exists (select 1 from public.bus_companies b where b.owner_id = v_uid and not exists (select 1 from public.test_spaces s where s.object_id = b.id)) then raise exception 'Vous avez déjà ce métier, ou une demande en cours'; end if;
  insert into public.profile_roles (profile_id, role, status, decided_at) values (v_uid, 'compagnie', 'actif', now());
  insert into public.bus_companies (owner_id, name, phone, address, station_zone) values (v_uid, 'Ma compagnie (essai)', '0700000000', 'Gare d''essai, Adjamé', 'Adjamé') on conflict (owner_id) do update set name = excluded.name returning id into c;
  insert into public.test_spaces (profile_id, role, object_id) values (v_uid, 'compagnie', c);
  insert into public.bus_vehicles (company_id, plate, model, seats, approved) values (c, 'TE-' || v_code || '-B1', 'Autocar 50 places (essai)', 50, true) returning id into v1;
  insert into public.bus_vehicles (company_id, plate, model, seats, approved) values (c, 'TE-' || v_code || '-B2', 'Autocar 40 places (essai)', 40, true) returning id into v2;
  delete from public.notifications where created_at = now() and body like '%TE-' || v_code || '%';
  -- Un départ bientôt, à embarquer tout de suite, puis trois autres.
  t := date_trunc('hour', now()) + interval '2 hours'; if t < now() + interval '80 minutes' then t := t + interval '30 minutes'; end if;
  with n as (insert into public.bus_departures (company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) values
      (c, v1, 'Abidjan', 'Yamoussoukro', t, t + interval '210 minutes', 4000),
      (c, v2, 'Abidjan', 'Bouaké', public.doc_today() + 1 + time '08:00', public.doc_today() + 1 + time '13:30', 6000),
      (c, v2, 'Bouaké', 'Abidjan', public.doc_today() + 1 + time '15:30', public.doc_today() + 1 + time '21:00', 6000),
      (c, v1, 'Yamoussoukro', 'Abidjan', public.doc_today() + 2 + time '07:00', public.doc_today() + 2 + time '10:30', 4000) returning id, departs_at)
    select array_agg(id order by departs_at) into d from n;
  -- Premiers voyageurs et premiers colis, par les fonctions habituelles.
  select array_agg(id) into e from (select p.profile_id id from public.wallets p join public.profiles q on q.id = p.profile_id and q.status = 'actif' where p.profile_id = any(public.sim_ids()) and p.balance_fcfa > 100000 order by md5(p.profile_id::text || c) limit 12) z;
  for i in 1 .. coalesce(cardinality(e), 0) loop
    x := d[case when i <= 7 then 1 when i <= 10 then 2 else 3 end];
    perform public.sim_as(e[i]);
    begin
      perform public.bus_book(x, jsonb_build_array(jsonb_build_object('seat', 3 * i - 1, 'name', noms[i]), jsonb_build_object('seat', 3 * i, 'name', noms[1 + i % 12])), case when i % 4 = 0 then 1 else 0 end); k := k + 1;
      if i in (1, 2, 8) then perform public.colis_send(x, noms[13 - i], '0700000000', 2, 'petit', 'standard', 'standard', 5000, true, null, null); end if;
    exception when others then raise warning 'espace compagnie : %', sqlerrm;
    end;
  end loop;
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true); perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  if k = 0 then raise exception 'Les voyageurs fictifs ne répondent pas : réessayez dans quelques minutes'; end if;
end;
$$;

-- Retirer une compagnie d'essai. S'il reste des billets, elle est seulement mise hors service ; space_end() repasse après l'effacement.
create or replace function public.space_drop_company(p_company uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  begin
    delete from public.bus_ratings where company_id = p_company; delete from public.bus_lost where company_id = p_company; delete from public.bus_queues where company_id = p_company;
    delete from public.bus_departures where company_id = p_company; delete from public.bus_staff where company_id = p_company; delete from public.bus_drivers where company_id = p_company; delete from public.colis_staff where company_id = p_company;
    delete from public.bus_vehicles where company_id = p_company; delete from public.bus_companies where id = p_company;
  exception when foreign_key_violation then update public.bus_vehicles set approved = false where company_id = p_company;
  end;
end;
$$;
alter function public.space_close(public.transvia_role) rename to space_close_solo;
create or replace function public.space_close(p_role public.transvia_role) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); s public.test_spaces; r record;
begin
  if p_role is distinct from 'compagnie' then perform public.space_close_solo(p_role); return; end if;
  if v_uid is null then raise exception 'Connexion requise'; end if;
  perform pg_advisory_xact_lock(hashtext('espace' || v_uid::text));
  select * into s from public.test_spaces where profile_id = v_uid and role = p_role and closed_at is null for update;
  if not found then raise exception 'Cet espace d''essai n''est pas ouvert'; end if;
  if exists (select 1 from public.bus_departures where company_id = s.object_id and status = 'en_route') then raise exception 'Un autocar est en route : terminez d''abord ce départ'; end if;
  for r in select id from public.bus_departures where company_id = s.object_id and status = 'programme' loop perform public.bus_cancel_departure(r.id); end loop;   -- voyageurs fictifs remboursés
  delete from public.profile_roles where profile_id = v_uid and role = p_role;
  update public.test_spaces set closed_at = now() where id = s.id;
  perform public.space_drop_company(s.object_id);
end;
$$;

-- Les voyageurs continuent d'arriver, donnent leur avis, et envoient quelques colis.
create or replace function public.sim_travellers(p_e uuid[]) returns table (who uuid, act text)
language sql stable security definer set search_path = public as $$
  with s as materialized (select profile_id, object_id from public.test_spaces where closed_at is null and role = 'compagnie'),
  c as materialized (select p.profile_id id, x.full_name from public.wallets p join public.profiles x on x.id = p.profile_id and x.status = 'actif' where p.profile_id = any(p_e) and p.balance_fcfa > 200000)
  select w.id, format('select public.bus_book(%L, %L::jsonb, 0)', d.id, jsonb_build_array(jsonb_build_object('seat', f.n, 'name', w.full_name)))
    from s join public.bus_departures d on d.company_id = s.object_id and d.status = 'programme' and d.sales_open and d.departs_at > now() + interval '20 minutes' join public.bus_vehicles v on v.id = d.vehicle_id
    cross join lateral (select count(*) n from public.bus_booking_seats b where b.departure_id = d.id and b.active) q
    cross join lateral (select n from generate_series(1, v.seats) n where not exists (select 1 from public.bus_booking_seats b where b.departure_id = d.id and b.seat_no = n and b.active) and not exists (select 1 from public.bus_holds h where h.departure_id = d.id and h.expires_at > now()) order by md5(d.id::text || n) limit 1) f
    cross join lateral (select id, full_name from c where not exists (select 1 from public.bus_bookings b where b.departure_id = d.id and b.passenger_id = c.id) order by md5(d.id::text || c.id) limit 1) w
    where q.n < v.seats * 0.6 and extract(minute from now())::int % 3 = 0
  union all select w.id, format('select public.colis_send(%L, %L, %L, 3, %L, %L, %L, 5000, true, null, null)', d.id, w.full_name, '0700000000', 'petit', 'standard', 'standard')
    from s join public.bus_departures d on d.company_id = s.object_id and d.status = 'programme' and d.departs_at > now() + interval '70 minutes' and not d.intl
    cross join lateral (select id, full_name from c order by md5(d.id::text || c.id || 'colis') limit 1) w
    where (select count(*) from public.colis_parcels p where p.departure_id = d.id) < 2 and extract(minute from now())::int % 5 = 0
  union all select b.passenger_id, format('select public.bus_rate(%L, %s, %L, null)', b.id, 4 + (('x' || substr(md5(b.id::text), 1, 2))::bit(8)::int % 2), (array['Départ à l''heure, voyage agréable.', 'Autocar propre et chauffeur prudent.', 'Bon voyage, un peu chaud à l''arrivée.', 'Personnel accueillant.'])[1 + ('x' || substr(md5(b.id::text), 3, 2))::bit(8)::int % 4])
    from s join public.bus_departures d on d.company_id = s.object_id and d.status = 'termine' join public.bus_bookings b on b.departure_id = d.id and b.status = 'arrive' and b.passenger_id = any(p_e)
    where not exists (select 1 from public.bus_ratings r where r.booking_id = b.id) and (select count(*) from public.bus_ratings r join public.bus_bookings y on y.id = r.booking_id where y.departure_id = d.id) < 5 and d.arrives_at > now() - interval '10 days'
$$;

create trigger space_guard before insert or update of departure_id on public.bus_bookings for each row execute function public.space_guard();
create trigger space_guard before insert or update of departure_id on public.colis_parcels for each row execute function public.space_guard();

do $$
declare d text; n text; f record;
begin
  d := pg_get_functiondef('public.space_guard()'::regprocedure);
  n := replace(d, '  else select array[driver_id] into v_who', '  elsif tg_table_name in (''bus_bookings'', ''colis_parcels'') then
    select array[b.owner_id] into v_who from public.bus_departures x join public.bus_companies b on b.id = x.company_id where x.id = new.departure_id; v_role := ''compagnie'';
    if tg_table_name = ''bus_bookings'' then v_client := new.passenger_id; else v_client := new.sender_id; end if;   -- vente au guichet : pas de compte, noms inventés
  else select array[driver_id] into v_who');
  if n = d then raise exception 'Lot 58 : space_guard'; end if; execute n;
  d := pg_get_functiondef('public.space_end()'::regprocedure);
  n := replace(d, 'perform public.space_drop(s);', 'if s.role = ''compagnie'' then
      -- Fermée puis devenue une vraie compagnie : on n''y touche pas.
      if s.closed_at is null or not exists (select 1 from public.profile_roles where profile_id = s.profile_id and role = ''compagnie'') then perform public.space_drop_company(s.object_id); end if;
    else perform public.space_drop(s); end if;');
  if n = d then raise exception 'Lot 58 : space_end'; end if; execute n;
  d := pg_get_functiondef('public.sim_run()'::regprocedure);
  n := replace(d, 'select * from public.sim_clients(e) limit 200', 'select * from public.sim_clients(e) union all select * from public.sim_travellers(e) limit 200');
  if n = d then raise exception 'Lot 58 : sim_run'; end if; execute n;
  d := pg_get_functiondef('public.sim_codes(uuid[])'::regprocedure);
  n := replace(d, ') x where x.who is not null', 'union all select b.owner_id, c.id, c.otp, c.ref, ''/colis/gare'' from public.colis_parcels c join public.bus_departures d on d.id = c.departure_id join public.bus_companies b on b.id = d.company_id where c.sender_id = any(p_e) and c.status = ''arrive'' and c.place = ''gare_arrivee'' and public.space_is(b.owner_id, ''compagnie'')
    ) x where x.who is not null');
  if n = d then raise exception 'Lot 58 : sim_codes'; end if; execute n;
  -- Départs d'essai invisibles dans toutes les recherches.
  for f in select * from (values ('public.bus_search(text, text, date)', 'where auth.uid() is not null and d.status = ''programme'' and d.sales_open'), ('public.colis_departures(text, text)', 'where auth.uid() is not null and not d.intl'),
      ('public.vis_trips(text, text, date)', 'where d.status = ''programme'' and d.sales_open'), ('public.vis_combo(text, text, date)', 'where d.status = ''programme'' and d.sales_open')) v(sig, bit) loop
    d := pg_get_functiondef(f.sig::regprocedure); n := replace(d, f.bit, f.bit || ' and not public.space_is(c.owner_id, ''compagnie'')');
    if n = d then raise exception 'Lot 58 : %', f.sig; end if; execute n;
  end loop;
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('space_open', 'space_open_solo', 'space_close', 'space_close_solo', 'space_drop_company', 'sim_travellers') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('space_open', 'space_close') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
