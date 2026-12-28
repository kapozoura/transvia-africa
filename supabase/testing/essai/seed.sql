-- Jeu d'essai Transvia : 140 comptes fictifs « (essai) » + les rôles du Fondateur. Effacement : purge.sql
create or replace function pg_temp.pp(k int, n int) returns uuid language sql as $$ select case when n = 0 then (select id from public.profiles where staff_role = 'fondateur' and full_name not like '%(essai)' order by created_at limit 1) else ('e55a1000-0000-4000-8000-' || lpad(k::text, 6, '0') || lpad(n::text, 6, '0'))::uuid end $$;
create or replace function pg_temp.me(u uuid) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', coalesce(u::text, ''), true), set_config('request.jwt.claim.role', 'authenticated', true), set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated')::text, true); end $$;
create or replace function pg_temp.dd(u uuid, s text, r text, labels text[]) returns void language sql as $$
  insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review)
  select u, s::doc_subject, r, l, u || '/essai-' || gen_random_uuid() || '.jpg', 'image/jpeg', 100000, case when public.doc_needs_expiry(l) then current_date + 300 end, 'accepte' from unnest(labels) l where not exists (select 1 from public.documents d where d.owner_id = u and d.subject = s::doc_subject and d.subject_ref = r and d.label = l and d.replaced_at is null) $$;
create or replace function pg_temp.vd(u uuid, v uuid) returns void language sql as $$ select pg_temp.dd(u, 'vehicule', v::text, array['Carte grise', 'Assurance', 'Visite technique']) $$;

do $seed$
declare
  k int; n int; i int; u uuid; b uuid := pg_temp.pp(1, 0); v uuid; d uuid; x uuid; y uuid; s text; r record; p int; q int; t timestamptz; day0 timestamptz := date_trunc('day', now());
  noms text[] := array['Awa Koné','Yao Kouassi','Mariam Traoré','Koffi Konan','Fatou Bamba','Serge Aka','Aminata Diallo','Jean Brou','Salimata Ouattara','Eric N''Guessan'];
  genre text[] := array['Client','Patron','Chauffeur car','Conducteur','Chauffeur VTC','Flotte VTC','Camionneur','Transporteur','Salarié fret','Loueur','Opérateur','Coursier','Relais','Entreprise'];
  roles text[] := array[null,'compagnie','chauffeur_autocar','conducteur_covoiturage','chauffeur_vtc','flotte_vtc','chauffeur_fret','flotte_fret','chauffeur_fret_salarie','loueur','operateur_tp','coursier','point_relais',null];
  villes text[] := array['Abidjan','Bouaké','Yamoussoukro','Korhogo','San Pédro']; zones text[] := array['Plateau','Adjamé','Cocody','Riviera','Angré','Marcory','Treichville','Koumassi','Port-Bouët','Yopougon','Abobo'];
  cies text[] := array['Ivoire Voyages','Savane Express','Lagune Cars','Baobab Transport','Étoile du Nord','Akwaba Lignes','Comoé Voyages','Bandama Express','Tropique Cars','Éléphant Lignes'];
  dep uuid[] := '{}'; cov uuid[] := '{}'; old_dep uuid[] := '{}'; relay uuid[] := '{}'; line uuid[] := '{}'; loc uuid[] := '{}'; mis uuid[] := '{}';
begin
  if b is null then raise exception 'Fondateur introuvable'; end if;
  if exists (select 1 from public.profiles where full_name like '%(essai)') then raise exception 'Jeu d''essai déjà en place'; end if;
  -- 1. Comptes, sans mot de passe, donc sans connexion possible
  for k in 1 .. 14 loop for n in 1 .. 10 loop
    u := pg_temp.pp(k, n); s := format('essai-%s-%s@essai.transvia.invalid', k, n);
    if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users' and column_name = 'aud') then
      execute 'insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, confirmation_token, recovery_token, email_change_token_new, email_change, raw_app_meta_data, raw_user_meta_data, created_at, updated_at) values (''00000000-0000-0000-0000-000000000000'', $1, ''authenticated'', ''authenticated'', $2, '''', now(), '''', '''', '''', '''', ''{"provider":"email","providers":["email"]}'', $3, now(), now())'
        using u, s, jsonb_build_object('full_name', noms[n] || ', ' || genre[k] || ' (essai)', 'phone', '+2250000' || lpad(k::text, 2, '0') || lpad(n::text, 4, '0'), 'city', villes[1 + n % 5]);
    else execute 'insert into auth.users (id, email, raw_user_meta_data) values ($1, $2, $3)' using u, s, jsonb_build_object('full_name', noms[n] || ', ' || genre[k] || ' (essai)', 'phone', '+2250000' || lpad(k::text, 2, '0') || lpad(n::text, 4, '0'), 'city', villes[1 + n % 5]); end if;
  end loop; end loop;
  -- 2. Identités et rôles (n = 0 : le Fondateur, pour entrer dans tous les espaces)
  for k in 1 .. 14 loop for n in 0 .. 10 loop
    u := pg_temp.pp(k, n);
    perform pg_temp.dd(u, 'identite', '', array['Pièce d''identité (recto)']);
    insert into public.identity_checks (profile_id, doc_type, doc_number, status, decided_at, decided_by) values (u, 'CNI', 'ESSAI' || k || '-' || n, 'verifie', now(), b) on conflict do nothing;
    update public.profiles set id_verified = true where id = u and not id_verified;
    if roles[k] is not null then
      perform pg_temp.dd(u, 'role', roles[k], (select required_docs from public.role_catalog where role::text = roles[k]));
      insert into public.profile_roles (profile_id, role, status, documents, decided_at, decided_by) select u, roles[k]::transvia_role, 'actif', required_docs, now(), b from public.role_catalog where role::text = roles[k];
    end if;
  end loop; end loop;
  -- 3. Wallets
  for k in 1 .. 14 loop for n in 0 .. 10 loop
    if n = 0 and k <> 1 then continue; end if;
    if k not in (1, 2, 14) then continue; end if;
    perform pg_temp.me(pg_temp.pp(k, n)); for i in 1 .. 10 loop perform public.wallet_topup_simulated(100000); end loop;
  end loop; end loop;
  -- 4. Autocar : 11 compagnies, 22 autocars, un chauffeur chacune, un départ passé et trois à venir
  for n in 0 .. 10 loop
    u := pg_temp.pp(2, n); perform pg_temp.me(u);
    perform public.bus_register_company(case when n = 0 then 'Transvia Lignes' else cies[n] end || ' (essai)', '+2250000020' || lpad(n::text, 3, '0'));
    perform public.bus_company_profile(case when n = 0 then 'Transvia Lignes' else cies[n] end || ' (essai)', '+2250000020' || lpad(n::text, 3, '0'), 'Gare fictive n° ' || n);
    perform public.bus_station_set(zones[1 + n]);
    perform public.bus_add_driver((select email from auth.users where id = pg_temp.pp(3, n)));
    if n > 0 then perform public.bus_team_add((select email from auth.users where id = pg_temp.pp(1, n)), 'gare'); end if;
    for i in 1 .. 2 loop
      perform public.bus_add_vehicle(format('ES-%s%s-BU', n, i), case i when 1 then 'Mercedes Tourismo' else 'Yutong ZK6122' end, case i when 1 then 50 else 40 end);
    end loop;
    for r in select bv.id from public.bus_vehicles bv join public.bus_companies c on c.id = bv.company_id where c.owner_id = u loop perform pg_temp.vd(u, r.id); update public.bus_vehicles set approved = true where id = r.id; end loop;
    select bv.id into v from public.bus_vehicles bv join public.bus_companies c on c.id = bv.company_id where c.owner_id = u and bv.seats = 50;
    for i in 1 .. 4 loop
      t := case when i = 1 then day0 + interval '40 days' else day0 + make_interval(days => (i - 1) * 3 - 2 + n % 3, hours => 6 + n) end;
      x := public.bus_publish_departure(v, case when i % 2 = 1 then 'Abidjan' else villes[2 + n % 4] end, case when i % 2 = 1 then villes[2 + n % 4] else 'Abidjan' end, t, t + interval '6 hours', 6000 + 500 * (n % 5), pg_temp.pp(3, n));
      if i = 1 then old_dep := old_dep || x; else dep := dep || x; end if;
    end loop;
  end loop;
  -- billets : trois voyageurs par départ passé, deux par départ à venir
  for i in 1 .. 11 loop for q in 1 .. 3 loop
    perform pg_temp.me(pg_temp.pp(1, 1 + (i + q * 3) % 10));
    if exists (select 1 from public.bus_staff st join public.bus_departures bd on bd.company_id = st.company_id where bd.id = old_dep[i] and st.profile_id = auth.uid()) then continue; end if;
    perform public.bus_book(old_dep[i], jsonb_build_array(jsonb_build_object('seat', q * 4, 'name', 'Voyageur ' || q || ' (essai)', 'phone', null)), 0);
  end loop; end loop;
  for i in 1 .. cardinality(dep) loop for q in 1 .. 2 loop
    perform pg_temp.me(pg_temp.pp(1, 1 + (i * 3 + q * 4) % 10));
    perform public.bus_book(dep[i], jsonb_build_array(jsonb_build_object('seat', q * 5, 'name', 'Voyageur ' || q || ' (essai)', 'phone', null)), q - 1);
  end loop; end loop;
  -- le Fondateur a aussi trois billets, chez d'autres compagnies
  perform pg_temp.me(b);
  for i in 1 .. 3 loop perform public.bus_book(dep[3 * i + i], jsonb_build_array(jsonb_build_object('seat', 20, 'name', 'Moi (essai)', 'phone', null)), 0); end loop;
  -- 5. Points relais et coursiers
  for n in 0 .. 10 loop
    u := pg_temp.pp(13, n); perform pg_temp.me(u);
    perform public.colis_relay_save('Boutique ' || case when n = 0 then 'Transvia' else split_part(noms[n], ' ', 1) end || ' (essai)', villes[1 + n % 5], case when n % 5 = 0 then zones[2 + n / 2] else 'Centre' end, 'Adresse fictive ' || n, '8 h - 20 h', '+2250000130' || lpad(n::text, 3, '0'));
    select id into x from public.colis_relays where owner_id = u; relay := relay || x;
    perform pg_temp.me(b); perform public.colis_relay_decide(x, true, null);
    u := pg_temp.pp(12, n); perform pg_temp.me(u);
    perform public.colis_courier_save(villes[1 + n % 5], case when n % 5 = 0 then zones[2 + n / 2] else 'Centre' end, case when n % 2 = 0 then 'moto' else 'camionnette' end, 'ES-' || n || '-CO'); perform public.colis_courier_online(true);
  end loop;
  -- 6. Colis : 22 envois, gare, domicile ou relais
  for i in 1 .. 22 loop
    x := dep[i]; select * into r from public.bus_departures where id = x;
    perform pg_temp.me(case when i in (5, 11, 17) then b else pg_temp.pp(1, 1 + i % 10) end);
    select id into y from public.colis_relays cr where cr.city = r.destination and cr.owner_id <> auth.uid() order by (cr.owner_id = b) desc, cr.name limit 1;
    perform public.colis_send(x, 'Destinataire ' || i || ' (essai)', '+2250000990' || lpad(i::text, 3, '0'), 1 + i % 4, (array['petit','moyen','grand'])[1 + i % 3]::colis_size, 'standard', 'standard', 15000, true,
      case when i % 3 = 2 then jsonb_build_object('mode', 'domicile', 'zone', case when r.origin = 'Abidjan' then 'Cocody' else 'Centre' end, 'address', 'Rue fictive ' || i, 'name', 'Expéditeur (essai)', 'phone', '+2250000990999', 'date', ((r.departs_at - interval '20 hours') at time zone 'UTC')::date, 'hour', 8) end,
      case when i % 4 = 0 then jsonb_build_object('mode', 'relais', 'relay', y) end);
  end loop;
  -- 7. Covoiturage : 11 conducteurs, 33 trajets, un trajet passé chacun
  for n in 0 .. 10 loop
    u := pg_temp.pp(4, n); perform pg_temp.me(u);
    perform public.carpool_vehicle_add('ES-' || n || '-CV', (array['Toyota Corolla','Peugeot 508','Hyundai Accent','Renault Duster'])[1 + n % 4], 'Gris', 2019, 4);
    select id into v from public.carpool_vehicles where owner_id = u; perform pg_temp.vd(u, v); update public.carpool_vehicles set approved = true where id = v;
    for i in 1 .. 3 loop
      t := case when i = 3 then day0 + interval '45 days' else day0 + make_interval(days => i * 4 - 2 + n % 4, hours => 7 + n) end;
      s := villes[2 + (n + i) % 4];
      perform public.carpool_publish(case when i % 2 = 0 then s else 'Abidjan' end, case when i % 2 = 0 then 'Abidjan' else s end, t, 4, least(8000, (select round(public.carpool_suggested_price('Abidjan', s) / 100) * 100)::int), n % 3 <> 0 or i = 3, v, 'Station-service fictive, ' || zones[1 + n], '{}', 'moyen', array['climatisation'], false, null, 'Trajet d''essai');
    end loop;
  end loop;
  for r in select ct.id, ct.driver_id, ct.departs_at, row_number() over (order by ct.departs_at, ct.id) rn from public.carpool_trips ct loop
    for q in 1 .. 2 loop perform pg_temp.me(pg_temp.pp(1, 1 + ((r.rn + q * 2) % 10)::int)); perform public.carpool_book(r.id, 1); end loop;
    if r.rn in (4, 9) and r.driver_id <> b then perform pg_temp.me(b); perform public.carpool_book(r.id, 1); end if;
  end loop;
  -- 8. VTC : 11 chauffeurs, 11 flottes, 33 courses terminées et 11 courses programmées
  for n in 0 .. 10 loop
    u := pg_temp.pp(5, n); perform pg_temp.me(u);
    perform public.vtc_add_vehicle('ES-' || n || '-VT', 'Toyota Yaris', 'standard', 4);
    select id into v from public.vtc_vehicles where owner_id = u and plate = upper('ES-' || n || '-VT'); perform pg_temp.vd(u, v); update public.vtc_vehicles set approved = true where id = v;
    for i in 1 .. 3 loop
      perform pg_temp.me(u); perform public.vtc_set_online(true, v, zones[1 + n]);
      perform pg_temp.me(pg_temp.pp(1, 1 + (n + i) % 10)); x := public.vtc_request(zones[1 + n], zones[1 + (n + i) % 11], 'standard');
      perform pg_temp.me(u); perform public.vtc_accept(x); perform public.vtc_arrive(x); perform public.vtc_start(x, (select pin from public.vtc_rides where id = x)); perform public.vtc_complete(x);
      perform pg_temp.me(pg_temp.pp(1, 1 + (n + i) % 10)); perform public.vtc_rate(x, 3 + (n + i) % 3, 'Course d''essai');
    end loop;
    u := pg_temp.pp(6, n); perform pg_temp.me(u); perform public.vtc_fleet_save('Flotte ' || case when n = 0 then 'Transvia' else split_part(noms[n], ' ', 2) end || ' (essai)');
    perform public.vtc_add_vehicle('ES-' || n || '-FL', 'Suzuki Dzire', 'eco', 4);
    select id into v from public.vtc_vehicles where owner_id = u and plate = upper('ES-' || n || '-FL'); perform pg_temp.vd(u, v); update public.vtc_vehicles set approved = true where id = v;
    perform public.vtc_assign(v, (select email from auth.users where id = pg_temp.pp(5, 1 + (n + 1) % 10)), 40);
    perform pg_temp.me(pg_temp.pp(5, 1 + (n + 1) % 10)); perform public.vtc_assignment_answer((select id from public.vtc_assignments where vehicle_id = v), true);
    perform pg_temp.me(case when n = 0 then b else pg_temp.pp(1, n) end);
    perform public.vtc_book(zones[1 + n], zones[1 + (n + 3) % 11], case when n % 2 = 0 then 'standard' else 'eco' end::vtc_category, '{}', day0 + make_interval(days => 3 + n, hours => 9));
  end loop;
  -- 9. Fret : 11 camionneurs, 11 entreprises avec un chauffeur salarié, 22 demandes
  for n in 0 .. 10 loop
    u := pg_temp.pp(7, n); perform pg_temp.me(u); perform public.fret_add_truck('ES-' || n || '-FR', 'Renault Kerax', 'plateau', 40, 20000);
    u := pg_temp.pp(8, n); perform pg_temp.me(u); perform public.fret_fleet_save('Transports ' || case when n = 0 then 'Transvia' else split_part(noms[n], ' ', 2) end || ' (essai)'); perform public.fret_add_truck('ES-' || n || '-FF', 'Volvo FH', 'semi', 80, 30000);
    perform public.fret_driver_invite((select email from auth.users where id = pg_temp.pp(9, case when n = 0 then 10 when n = 10 then 0 else n end)));
    perform pg_temp.me(pg_temp.pp(9, case when n = 0 then 10 when n = 10 then 0 else n end)); perform public.fret_driver_answer(u, true);
  end loop;
  for r in select id, owner_id from public.fret_trucks loop perform pg_temp.vd(r.owner_id, r.id); update public.fret_trucks set approved = true where id = r.id; end loop;
  for i in 1 .. 22 loop
    perform pg_temp.me(case when i in (5, 14) then b else pg_temp.pp(14, 1 + i % 10) end);
    x := public.fret_create('Abidjan', villes[2 + i % 4], 'Zone industrielle fictive ' || i, 'Marché fictif ' || i, current_date + 4 + i % 9, (array['denrees','btp','generales'])[1 + i % 3]::fret_cargo_type, case when i % 2 = 0 then 'semi' else 'plateau' end::fret_truck_type, 'Marchandise d''essai n° ' || i, 4000 + 500 * i, 20, 'Destinataire (essai)', '+2250000980' || lpad(i::text, 3, '0'), null, i % 2 = 1);
    mis := mis || x;
    if i % 2 = 1 then
      for q in 0 .. 2 loop u := pg_temp.pp(7, (i + q) % 11); if u = auth.uid() then continue; end if; perform pg_temp.me(u); select id into v from public.fret_trucks where owner_id = u and truck_type = 'plateau';
        perform public.fret_offer(x, v, u, (select (round(quote_fcfa * (0.9 + 0.05 * q) / 500) * 500)::int from public.fret_missions where id = x), 'Offre d''essai'); end loop;
    elsif i <= 12 then
      n := i / 2 - 1; u := pg_temp.pp(8, n); if u = (select shipper_id from public.fret_missions where id = x) then u := pg_temp.pp(8, 9); n := 9; end if; perform pg_temp.me(u);
      select id into v from public.fret_trucks where owner_id = u and truck_type = 'semi'; perform public.fret_accept(x, v, pg_temp.pp(9, case when n = 0 then 10 when n = 10 then 0 else n end));
    end if;
  end loop;
  -- 10. Location : 22 véhicules, 11 demandes
  for n in 0 .. 10 loop
    u := pg_temp.pp(10, n); perform pg_temp.me(u);
    for i in 1 .. 2 loop
      perform public.rental_add_vehicle((array['voiture','utilitaire','camion'])[1 + (n + i) % 3]::rental_kind, format('ES-%s%s-LO', n, i), (array['Hyundai Tucson','Renault Master','Mercedes Atego'])[1 + (n + i) % 3], villes[1 + (n * i) % 5], case when (n * i) % 5 = 0 then zones[1 + n] else 'Centre' end, 'Annonce d''essai', i = 2, 25000 + 5000 * (n % 4), 100000, true, 10000);
    end loop;
    for r in select id from public.rental_vehicles where owner_id = u loop perform pg_temp.vd(u, r.id); update public.rental_vehicles set status = 'publiee' where id = r.id; loc := loc || r.id; end loop;
  end loop;
  for n in 0 .. 10 loop
    v := loc[2 * n + 1]; perform pg_temp.me(case when n = 5 then b else pg_temp.pp(1, 1 + n % 10) end); select * into r from public.rental_vehicles where id = v;
    x := public.rental_request(v, current_date + 3 + n, current_date + 4 + n, false, 'PERMIS-ESSAI', true, 2 * r.price_day_fcfa + r.deposit_fcfa);
    if n % 2 = 1 then perform pg_temp.me(r.owner_id); perform public.rental_accept(x); end if;
  end loop;
  -- 11. Transports publics : 11 opérateurs, une ligne chacun
  for n in 0 .. 10 loop
    u := pg_temp.pp(11, n); perform pg_temp.me(u);
    perform public.tp_save_operator('Bus ' || case when n = 0 then 'Transvia' else split_part(noms[n], ' ', 2) end || ' (essai)', 500, 2500, 9000);
    perform public.tp_submit_line('E' || (n + 1), 'bus', '05:30', '22:00', 15, true, 200 + 50 * (n % 3), jsonb_build_array(jsonb_build_object('name', 'Arrêt ' || zones[1 + n] || ' (essai)', 'zone', zones[1 + n], 'min', 0), jsonb_build_object('name', 'Arrêt ' || zones[1 + (n + 2) % 11] || ' (essai)', 'zone', zones[1 + (n + 2) % 11], 'min', 15), jsonb_build_object('name', 'Arrêt ' || zones[1 + (n + 5) % 11] || ' (essai)', 'zone', zones[1 + (n + 5) % 11], 'min', 35)));
    select id into x from public.tp_lines where operator_id = u; line := line || x;
    perform pg_temp.me(b); perform public.tp_decide_line(x, true, n % 2 = 0, null);
    if n > 0 then perform pg_temp.me(u); perform public.tp_add_controller((select email from auth.users where id = pg_temp.pp(1, n))); end if;
  end loop;
  for n in 1 .. 10 loop
    perform pg_temp.me(pg_temp.pp(1, n)); perform public.tp_buy('ticket', line[1 + n], null, 200 + 50 * (n % 3)); perform public.tp_buy('jour', pg_temp.pp(11, (n + 1) % 11), current_date, 500);
  end loop;
  perform pg_temp.me(b); perform public.tp_buy('semaine', pg_temp.pp(11, 3), current_date, 2500);
  -- 12. Entreprises clientes, avec trois collaborateurs
  for n in 0 .. 10 loop
    perform pg_temp.me(pg_temp.pp(14, n)); perform public.fret_company_save('Société ' || case when n = 0 then 'Transvia' else split_part(noms[n], ' ', 2) end || ' (essai)', 'ESSAI-' || n); perform public.corp_rules(500000, 50000, array['autocar','vtc','covoiturage','colis','fret','location','transports']);
    for q in 1 .. 3 loop perform public.fret_company_invite((select email from auth.users where id = pg_temp.pp(1, 1 + (n * 3 + q) % 10)), 100000); end loop;
    if n between 1 and 5 then perform public.corp_credit_ask(300000, 'Demande d''essai'); end if;
  end loop;
  for r in select company_id, profile_id from public.fret_company_members where status = 'invite' loop perform pg_temp.me(r.profile_id); begin perform public.fret_company_answer(r.company_id, true); exception when raise_exception then null; end; end loop;
  -- 13. Aide, idées, favoris, contacts, objets
  for n in 1 .. 10 loop
    perform pg_temp.me(pg_temp.pp(1, n));
    perform public.sup_create((array['paiement','compte','autre'])[1 + n % 3], 'Message d''essai n° ' || n || ' : question fictive pour tester la messagerie.');
    perform public.idea_send((array['autocar','vtc','colis'])[1 + n % 3], 'Idée d''essai n° ' || n || ' : texte fictif pour tester la boîte à idées.');
    perform public.fav_save(null, 'personne', 'Proche ' || n || ' (essai)', '+2250000970' || lpad(n::text, 3, '0'));
  end loop;
  -- 14. Dossiers en attente, pour tester la validation : 10 demandes de rôle et 10 véhicules
  for n in 1 .. 10 loop
    u := pg_temp.pp(14, n); perform pg_temp.dd(u, 'role', 'loueur', (select required_docs from public.role_catalog where role = 'loueur')); insert into public.profile_roles (profile_id, role, status, documents) select u, 'loueur', 'en_attente', required_docs from public.role_catalog where role = 'loueur';
    u := pg_temp.pp(5, n); perform pg_temp.me(u); perform public.vtc_add_vehicle('ES-' || n || '-AT', 'Kia Rio', 'confort', 4); perform pg_temp.vd(u, (select id from public.vtc_vehicles where plate = upper('ES-' || n || '-AT')));
  end loop;
  -- 15. Le passé : autocars et covoiturages arrivés, notés
  for i in 1 .. 11 loop
    select * into r from public.bus_departures where id = old_dep[i];
    update public.bus_departures set departs_at = now() - make_interval(mins => 10), arrives_at = now() + interval '6 hours' where id = old_dep[i];
    perform pg_temp.me(pg_temp.pp(3, i - 1));
    for x, s in select id, ref from public.bus_bookings where departure_id = old_dep[i] loop perform public.bus_board(old_dep[i], s); end loop;
    perform public.bus_start_departure(old_dep[i]); perform public.bus_complete_departure(old_dep[i]);
    update public.bus_departures set departs_at = now() - make_interval(days => 1 + i, hours => 6), arrives_at = now() - make_interval(days => 1 + i) where id = old_dep[i];
    for d, u in select id, passenger_id from public.bus_bookings where departure_id = old_dep[i] and passenger_id is not null loop perform pg_temp.me(u); perform public.bus_rate(d, 3 + (i + 1) % 3, 'Avis d''essai', 4); end loop;
  end loop;
  for r in select id, driver_id from public.carpool_trips where departs_at > now() + interval '40 days' loop
    update public.carpool_trips set departs_at = now() - interval '12 hours' where id = r.id; perform pg_temp.me(r.driver_id);
    for x, s in select id, code from public.carpool_bookings where trip_id = r.id and status = 'confirmee' loop perform public.carpool_board(x, s); end loop;
    perform public.carpool_complete_trip(r.id); update public.carpool_trips set departs_at = now() - interval '3 days' where id = r.id;
    for x, u in select id, passenger_id from public.carpool_bookings where trip_id = r.id loop perform pg_temp.me(u); begin perform public.sec_rate(x, 4, 'Avis d''essai'); exception when raise_exception then null; end; end loop;
  end loop;
  -- 15 bis. Signalements, objets perdus, litiges fret, files d'attente
  i := 0;
  for x, u in select id, passenger_id from public.vtc_rides where status = 'terminee' order by created_at, id loop
    i := i + 1; perform pg_temp.me(u);
    if i <= 10 then perform public.sec_report('vtc', x, (array['retard','comportement','vehicule'])[1 + i % 3], 'Signalement d''essai n° ' || i || ', texte fictif.');
    elsif i <= 20 then perform public.vtc_lost_declare(x, 'Objet d''essai n° ' || i || ' : parapluie noir'); end if;
  end loop;
  i := 0;
  for x, u in select id, passenger_id from public.bus_bookings where departure_id = any (old_dep) order by created_at, id loop i := i + 1; exit when i > 10; perform pg_temp.me(u); perform public.bus_lost_declare(x, 'Objet d''essai n° ' || i || ' : sac bleu'); end loop;
  update public.fret_missions set pickup_date = current_date where status = 'acceptee' and id = any (mis[1:8]);
  for x, u in select id, shipper_id from public.fret_missions where status = 'acceptee' and pickup_date = current_date loop perform pg_temp.me(u); perform public.fret_claim(x, 'comportement', 'Litige d''essai : texte fictif pour tester la décision.'); end loop;
  for n in 0 .. 10 loop
    perform pg_temp.me(pg_temp.pp(2, n)); perform public.queue_open('Abidjan', true); select q2.id into x from public.bus_queues q2 join public.bus_companies c on c.id = q2.company_id where c.owner_id = pg_temp.pp(2, n);
    for q in 1 .. 3 loop perform pg_temp.me(pg_temp.pp(1, 1 + (n + q * 2) % 10)); begin perform public.queue_take(x, 'billet'); exception when raise_exception then null; end; end loop;
  end loop;
  -- 16. On ne garde que 15 notifications non lues pour le Fondateur
  update public.notifications set read_at = now() where profile_id = b and id not in (select id from public.notifications where profile_id = b order by id desc limit 15);
  perform pg_temp.me(null);
end $seed$;
