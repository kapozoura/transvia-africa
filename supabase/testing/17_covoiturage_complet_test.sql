-- Tests réels du Lot 17 (Covoiturage complet).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000171' || n::text $$;
create function th.as_user(p_uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid, ''), false);
  perform set_config('request.jwt.claim.role', case when p_uid is null then 'anon' else 'authenticated' end, false);
end $$;
create function th.expect_error(p_sql text, p_pattern text, p_label text) returns void language plpgsql as $$
begin
  begin execute p_sql;
  exception when others then
    if sqlerrm ilike '%' || p_pattern || '%' then raise notice 'OK   % (erreur attendue : %)', p_label, sqlerrm; return; end if;
    raise exception 'ECHEC % : erreur inattendue "%"', p_label, sqlerrm;
  end;
  raise exception 'ECHEC % : aucune erreur levée', p_label;
end $$;
create function th.check_true(p_cond boolean, p_label text) returns void language plpgsql as $$
begin
  if p_cond is not true then raise exception 'ECHEC %', p_label; end if;
  raise notice 'OK   %', p_label;
end $$;
create table th.ids (k text primary key, v uuid);
grant all on th.ids to anon, authenticated;
create function th.keep(p_k text, p_v uuid) returns void language sql security definer as $$ insert into th.ids values (p_k, p_v) $$;
create function th.id(p_k text) returns uuid language sql security definer as $$ select v from th.ids where k = p_k $$;
create function th.bal(n int) returns bigint language sql security definer as $$ select balance_fcfa from public.wallets where profile_id = th.u(n)::uuid $$;
grant execute on all functions in schema th to anon, authenticated;

-- dernière notification d'une personne sur un dossier
create function th.last(n int, p_topic text) returns text language sql security definer as $$
  select title || ' | ' || body || ' | ' || link from public.notifications where profile_id = th.u(n)::uuid and topic like p_topic || '%' order by id desc limit 1 $$;
create function th.expect(n int, p_topic text, p_like text, p_label text) returns void language plpgsql as $$
begin
  if th.last(n, p_topic) ilike p_like then raise notice 'OK   %', p_label; else raise exception 'ECHEC % : reçu "%"', p_label, coalesce(th.last(n, p_topic), 'rien'); end if;
end $$;
grant execute on all functions in schema th to anon, authenticated;
create function th.t(p_k text) returns public.carpool_trips language sql security definer as $$ select x from public.carpool_trips x where id = th.id(p_k) $$;
create function th.b(p_k text) returns public.carpool_bookings language sql security definer as $$ select x from public.carpool_bookings x where id = th.id(p_k) $$;
create function th.last_trip(p_k text) returns void language sql security definer as $$ select th.keep(p_k, (select id from public.carpool_trips order by created_at desc, departs_at desc limit 1)) $$;
create function th.last_book(p_k text, n int, p_t text) returns void language sql security definer as $$ select th.keep(p_k, (select id from public.carpool_bookings where passenger_id = th.u(n)::uuid and trip_id = th.id(p_t) order by created_at desc limit 1)) $$;
create function th.move(p_k text, p_h numeric) returns void language sql security definer as $$ update public.carpool_trips set departs_at = now() + make_interval(mins => (p_h * 60)::int) where id = th.id(p_k) $$;
create function th.papers(p_owner int, p_vehicle uuid, p_exp int) returns void language sql security definer as $$
  insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review)
  select th.u(p_owner)::uuid, 'vehicule', p_vehicle::text, l, th.u(p_owner) || '/' || gen_random_uuid() || '.pdf', 'application/pdf', 10, case when l <> 'Carte grise' then current_date + p_exp end, 'initial' from unnest(array['Carte grise', 'Assurance', 'Visite technique']) l $$;
grant execute on all functions in schema th to anon, authenticated;

-- 1 conductrice, 2 passager, 3 passagère, 4 second passager, 5 curieux, 6 conducteur, 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'cov' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507555555' || n)
from (values (1,'Dana Conductrice'),(2,'Paul Passager'),(3,'Fanta Passagere'),(4,'Quentin Second'),(5,'Curieux Tiers'),(6,'Marc Conducteur'),(9,'Admin Dixsept')) x(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid; update public.profiles set id_verified = true where id in (th.u(1)::uuid, th.u(3)::uuid, th.u(6)::uuid);
insert into public.profile_roles (profile_id, role, status) select th.u(n)::uuid, 'conducteur_covoiturage', 'actif' from unnest(array[1, 6]) n;
select public.wallet_post(th.u(n)::uuid, 200000, 'recharge_simulee', 'essai', null) from unnest(array[2, 3, 4]) n;

-- ===== Véhicule =====
set role authenticated; select th.as_user(th.u(5)); select th.expect_error($q$select public.carpool_vehicle_add('AA1', 'Toyota Yaris', 'Rouge', 2018, 4)$q$, 'Rôle Conducteur', 'véhicule : rôle obligatoire');
select th.as_user(th.u(1)); select th.expect_error($q$select public.carpool_vehicle_add('AA1', 'Toyota Yaris', 'Rouge', 1950, 4)$q$, 'Année', 'année invalide');
select th.keep('v', public.carpool_vehicle_add('ci 100', 'Toyota Corolla', 'Gris', 2019, 4)); select th.expect(9, 'valider:', 'Véhicule à valider | Toyota Corolla CI 100%', 'équipe prévenue');
select th.expect_error($q$select public.carpool_vehicle_add('CI 100', 'Autre', 'Bleu', 2019, 4)$q$, 'déjà enregistrée', 'plaque unique');
reset role;
create function th.pub(p_from text, p_to text, p_h numeric, p_stops text[] default '{}', p_opts text[] default '{}', p_women boolean default false, p_circle uuid default null, p_days int[] default null, p_weeks int default 1, p_instant boolean default true, p_price int default 6000, p_seats int default 3) returns int language sql as $$
  select public.carpool_publish(p_from, p_to, now() + make_interval(mins => (p_h * 60)::int), p_seats, p_price, p_instant, th.id('v'), 'Station Total Adjamé', p_stops, 'moyen', p_opts, p_women, p_circle, 'Je pars à l''heure', p_days, p_weeks) $$;
grant execute on all functions in schema th to authenticated; set role authenticated; select th.as_user(th.u(1));
select th.expect_error($q$select th.pub('Abidjan', 'Bouaké', 48)$q$, 'véhicule approuvé', 'pas de publication sans véhicule approuvé');
select th.expect_error($q$select public.carpool_vehicle_approve(th.id('v'), true)$q$, 'Réservé', 'approbation : équipe seulement');
select th.as_user(th.u(9)); select th.expect_error($q$select public.carpool_vehicle_approve(th.id('v'), true)$q$, 'fichiers manquants', 'approbation : papiers obligatoires'); reset role; select th.papers(1, th.id('v'), 200); set role authenticated;
select th.as_user(th.u(9)); select public.carpool_vehicle_approve(th.id('v'), true); select th.expect(1, 'valider:', 'Validé par Transvia%/covoiturage/conducteur', 'conductrice prévenue');
select th.as_user(th.u(5)); select th.check_true((select count(*) from public.carpool_vehicles) = 0, 'véhicule invisible pour un tiers');

-- ===== Publication : contrôles =====
select th.as_user(th.u(1));
select th.expect_error($q$select th.pub('Abidjan', 'Bouaké', 48, '{San Pédro}')$q$, 'détour', 'détour trop grand refusé');
select th.expect_error($q$select th.pub('Abidjan', 'Korhogo', 48, '{Abidjan}')$q$, 'Étapes invalides', 'étape répétée refusée');
select th.expect_error($q$select th.pub('Abidjan', 'Bouaké', 48, '{}', '{jacuzzi}')$q$, 'Option inconnue', 'option inconnue');
select th.expect_error($q$select th.pub('Abidjan', 'Bouaké', 48, '{}', '{}', false, null, null, 1, true, 20000)$q$, 'Prix trop élevé', 'prix plafonné');
select th.expect_error($q$select th.pub('Abidjan', 'Bouaké', 48, '{}', '{}', false, null, null, 1, true, 6000, 5)$q$, '1 à 4', 'pas plus de places que le véhicule');
select th.expect_error($q$select th.pub('Abidjan', 'Bouaké', 48, '{}', '{}', true)$q$, 'entre femmes', 'trajet entre femmes : accès requis');
select th.expect_error($q$select public.carpool_publish('Abidjan', 'Bouaké', now() + interval '2 days', 3, 6000, true, th.id('v'), 'x')$q$, 'point de rencontre', 'point de rencontre obligatoire');

-- ===== Étapes, prix partiels, places libérées =====
select th.pub('Abidjan', 'Korhogo', 48, '{Yamoussoukro,Bouaké}', '{climatisation,musique}', false, null, null, 1, true, 11000); select th.last_trip('k');
select th.expect_error($q$select th.pub('Abidjan', 'Bouaké', 50)$q$, 'déjà un trajet', 'deux trajets en même temps refusés');
select th.as_user(th.u(2));
select th.check_true((select origin = 'Yamoussoukro' and destination = 'Bouaké' and km = 110 and price_fcfa = 1900 and seats_left = 3 and meeting_point like 'À convenir%' and driver_name = 'Dana' and vehicle = 'Toyota Corolla gris' from public.carpool_search('Yamoussoukro', 'Bouaké')), 'recherche sur une étape : 1 900 FCFA pour 110 km sur 630');
select th.check_true((select extract(epoch from departs_at - (th.t('k')).departs_at) = 240 * 60 from public.carpool_search('Yamoussoukro', 'Bouaké')), 'heure de passage estimée');
select th.check_true((select count(*) from public.carpool_search('Bouaké', 'Yamoussoukro')) = 0, 'pas dans le mauvais sens');
select th.check_true((select price_fcfa = 11000 from public.carpool_search('Abidjan', 'Korhogo', null, 1, null, '{climatisation}')) and (select count(*) from public.carpool_search('Abidjan', 'Korhogo', null, 1, null, '{pmr}')) = 0, 'filtre par option');
select th.expect_error($q$select * from public.carpool_trips where false or driver_id is null or (select count(*) from public.carpool_messages) > 0$q$, 'permission denied', 'messages illisibles directement'); select th.check_true((select count(*) from public.carpool_trips where id = th.id('k')) = 0, 'trajet : lecture directe fermée');
select th.check_true(public.carpool_book(th.id('k'), 3, 'Abidjan', 'Bouaké') = 1, 'réservation jusqu''à Bouaké'); select th.last_book('b1', 2, 'k');
select th.check_true((select amount_fcfa = 6100 * 3 and status = 'confirmee' from th.b('b1')) and th.bal(2) = 200000 - 18300, 'prix partiel débité (6 100 FCFA × 3)');
select th.as_user(th.u(3)); select th.expect_error($q$select public.carpool_book(th.id('k'), 1, 'Yamoussoukro', 'Bouaké')$q$, 'Pas assez', 'complet jusqu''à Bouaké'); select th.check_true(public.carpool_book(th.id('k'), 2, 'Bouaké', 'Korhogo') = 1, 'place revendue après Bouaké'); select th.last_book('b2', 3, 'k');
select th.expect_error($q$select public.carpool_book(th.id('k'), 1, 'Bouaké', 'Korhogo')$q$, 'déjà réservé', 'une seule réservation par trajet');
select th.as_user(th.u(4)); select th.expect_error($q$select public.carpool_book(th.id('k'), 1, 'Korhogo', 'Abidjan')$q$, 'dans ce sens', 'réservation dans le mauvais sens');
select th.as_user(th.u(1)); select th.expect_error($q$select public.carpool_update_trip(th.id('k'), 2, 'Gare de Yopougon', null)$q$, 'au moins 3', 'pas moins que les places vendues'); select public.carpool_update_trip(th.id('k'), 4, 'Gare de Yopougon', null); select th.expect(2, 'covoiturage:', 'Nouveau point de rencontre | Gare de Yopougon%', 'passager prévenu du nouveau lieu');

-- ===== Besoins particuliers : le conducteur décide =====
select th.as_user(th.u(4)); select public.carpool_book(th.id('k'), 1, null, null, 'petit', '{pmr}'); select th.last_book('b3', 4, 'k'); select th.check_true((th.b('b3')).status = 'en_attente', 'besoin PMR non prévu : validation du conducteur');
select th.as_user(th.u(1)); select th.check_true((select needs = '{pmr}' and phone is null from public.carpool_trip_passengers(th.id('k')) where booking_id = th.id('b3')), 'conductrice : besoin visible, téléphone caché'); select public.carpool_decide_booking(th.id('b3'), false); select th.check_true(th.bal(4) = 200000, 'refusé : remboursé');

-- ===== Messagerie =====
select th.as_user(th.u(4)); select public.carpool_send(th.id('k'), null, 'Bonjour, partez-vous bien à 10h30 ? Prix 11 000 FCFA ?'); select th.expect(1, 'message:', 'Message de Quentin | Bonjour%', 'question avant réservation');
select th.expect_error($q$select public.carpool_send(th.id('k'), null, 'Appelez moi au 07 07 07 07 07')$q$, 'Pas de numéro', 'numéro bloqué avant confirmation'); select th.expect_error($q$select public.carpool_send(th.id('k'), null, 'mon whatsapp stp')$q$, 'Pas de numéro', 'WhatsApp bloqué'); select th.expect_error($q$select public.carpool_send(th.id('k'), null, 'moi@mail.ci')$q$, 'Pas de numéro', 'e-mail bloqué'); select th.expect_error($q$select public.carpool_send(th.id('k'), null, '0.7.0.7.0.7.0.7.0.7')$q$, 'Pas de numéro', 'numéro déguisé bloqué');
select th.as_user(th.u(1)); select th.check_true((select unread = 1 and as_driver and other_name = 'Quentin' from public.carpool_threads()), 'conductrice : conversation non lue'); select count(*) from public.carpool_thread(th.id('k'), th.u(4)::uuid); select th.check_true((select unread = 0 from public.carpool_threads()), 'lue après ouverture'); select public.carpool_send(th.id('k'), th.u(4)::uuid, 'Oui, à l''heure'); select th.expect(4, 'message:', 'Message de Dana%', 'réponse reçue');
select th.expect_error($q$select public.carpool_send(th.id('k'), th.u(5)::uuid, 'Bonjour')$q$, 'ne vous a pas écrit', 'pas de message à un inconnu');
select th.as_user(th.u(2)); select public.carpool_send(th.id('k'), null, 'Mon numéro : 0707070707'); select th.check_true(true, 'numéro autorisé après confirmation');
select th.as_user(th.u(5)); select th.check_true((select count(*) from public.carpool_thread(th.id('k'), th.u(4)::uuid)) = 0, 'un tiers ne lit rien'); select th.as_user(th.u(9)); select th.check_true((select count(*) from public.carpool_thread(th.id('k'), th.u(4)::uuid)) = 0, 'équipe : rien sans signalement');

-- ===== Prise en charge, fin, paiement différé =====
select th.as_user(th.u(3)); select th.expect_error($q$select code from public.carpool_bookings$q$, 'permission denied', 'code illisible directement'); select set_config('th.c2', (select code from public.carpool_my_bookings()), false);
select th.as_user(th.u(2)); select set_config('th.c1', (select code from public.carpool_my_bookings()), false); select th.check_true((select plate = 'CI 100' and driver_phone is not null and refund_now = 18300 from public.carpool_my_bookings()), 'passager confirmé : plaque et téléphone visibles');
select th.as_user(th.u(1)); select th.expect_error($q$select public.carpool_board(th.id('b1'), current_setting('th.c1'))$q$, '2 h avant', 'prise en charge trop tôt'); reset role; select th.move('k', -1); set role authenticated;
select th.as_user(th.u(1)); select th.expect_error($q$select public.carpool_board(th.id('b1'), 'x')$q$, 'incorrect', 'code faux'); select th.check_true(public.carpool_board(th.id('b1'), current_setting('th.c1')) = 'Paul, 3 place(s)', 'passager à bord'); select th.expect_error($q$select public.carpool_board(th.id('b1'), current_setting('th.c1'))$q$, 'déjà à bord', 'second scan refusé');
select th.as_user(th.u(6)); select th.expect_error($q$select public.carpool_board(th.id('b2'), current_setting('th.c2'))$q$, 'introuvable', 'un autre conducteur ne valide pas');
select th.as_user(th.u(1)); select th.check_true(public.carpool_complete_trip(th.id('k')) = 18300 - 1464, 'fin : seul le passager vérifié est payé'); select th.check_true((th.b('b2')).status = 'confirmee' and th.bal(1) = 16836, 'passagère sans code : argent gardé'); select th.expect(3, 'covoiturage:', 'Avez-vous fait ce trajet%', 'passagère interrogée');
select public.carpool_release(); select th.check_true((th.b('b2')).status = 'confirmee', 'pas de paiement avant 24 h'); reset role; select th.move('k', -25); set role authenticated;
select th.as_user(th.u(5)); select th.check_true(public.carpool_release() = 0, 'un tiers ne déclenche rien'); select th.as_user(th.u(1)); select th.check_true(public.carpool_release() = 1 and (select status = 'terminee' and driver_net_fcfa + commission_fcfa = amount_fcfa from th.b('b2')), 'payée 24 h après, sans signalement');
select th.check_true((select trips = 1 and seats_offered = 4 and seats_sold = 3 and pending_fcfa = 0 and net_fcfa = th.bal(1) from public.carpool_driver_stats()), 'tableau de bord de la conductrice');

-- ===== Trajets réguliers =====
select th.as_user(th.u(1)); select th.check_true(th.pub('Abidjan', 'Yamoussoukro', 72, '{}', '{}', false, null, array[1,2,3,4,5,6,7], 1, true, 4000) = 7, 'sept dates publiées'); select th.last_trip('s7'); reset role; select th.keep('s1', (select id from public.carpool_trips where series_id = (th.t('s7')).series_id order by departs_at limit 1)); set role authenticated;
select th.as_user(th.u(1)); select th.expect_error($q$select th.pub('Abidjan', 'Yamoussoukro', 900, '{}', '{}', false, null, array[1], 9)$q$, '1 à 4', 'répétition limitée');
select th.as_user(th.u(4)); select public.carpool_book(th.id('s7'), 3); select th.as_user(th.u(2)); select set_config('th.b', th.bal(2)::text, false); select th.check_true(public.carpool_book(th.id('s1'), 1, null, null, 'petit', '{}', true) = 6, 'série réservée : six dates, la complète est sautée'); select th.check_true(th.bal(2) = current_setting('th.b')::bigint - 24000, 'série : 24 000 FCFA débités');
select th.as_user(th.u(3)); select th.check_true((select series_left = 7 from public.carpool_search(null, null, null, 1, null, '{}', 'tous', th.id('s1'))), 'série annoncée au passager');
select th.as_user(th.u(6)); select th.expect_error($q$select public.carpool_cancel_series((th.t('s1')).series_id)$q$, 'Aucun trajet', 'un autre n''annule pas la série'); select th.as_user(th.u(1)); select th.check_true(public.carpool_cancel_series((th.t('s1')).series_id) = 7, 'série annulée'); select th.check_true(th.bal(2) = current_setting('th.b')::bigint and th.bal(4) = 200000, 'tous remboursés');

-- ===== Entre femmes =====
select th.as_user(th.u(2)); select th.expect_error($q$select public.carpool_women_request()$q$, 'identité', 'identité vérifiée obligatoire'); select th.as_user(th.u(1)); select public.carpool_women_request(); select th.as_user(th.u(3)); select public.carpool_women_request(); select th.as_user(th.u(6)); select public.carpool_women_request();
select th.expect_error($q$select public.carpool_women_decide(th.u(6)::uuid, true)$q$, 'Réservé', 'décision : équipe seulement'); select th.as_user(th.u(9)); select public.carpool_women_decide(th.u(1)::uuid, true); select public.carpool_women_decide(th.u(3)::uuid, true); select public.carpool_women_decide(th.u(6)::uuid, false); select th.expect(3, 'femmes', 'Accès%activé%', 'passagère prévenue');
select th.as_user(th.u(1)); select th.pub('Abidjan', 'Bouaké', 48, '{}', '{}', true); select th.last_trip('w'); select th.as_user(th.u(3)); select th.check_true((select count(*) from public.carpool_search('Abidjan', 'Bouaké', null, 1, null, '{}', 'femmes')) = 1, 'visible entre femmes');
select th.as_user(th.u(2)); select th.check_true((select count(*) from public.carpool_search('Abidjan', 'Bouaké') where vehicle is not null) = 0, 'invisible pour les autres'); select th.expect_error($q$select public.carpool_book(th.id('w'), 1)$q$, 'indisponible', 'réservation impossible pour les autres'); select th.expect_error($q$select public.carpool_send(th.id('w'), null, 'Bonjour')$q$, 'introuvable', 'message impossible pour les autres');

-- ===== Groupes =====
select th.as_user(th.u(1)); select public.carpool_circle_create('Campus Bouaké', 'campus'); select set_config('th.code', (select code from public.carpool_my_circles()), false); select th.keep('c', (select id from public.carpool_my_circles())); select th.check_true(length(current_setting('th.code')) = 6, 'groupe créé, code à 6 caractères');
select th.pub('Abidjan', 'Bouaké', 72, '{}', '{}', false, th.id('c')); select th.last_trip('g'); select th.as_user(th.u(4)); select th.check_true((select count(*) from public.carpool_search('Abidjan', 'Bouaké') where vehicle is not null) = 0, 'trajet du groupe invisible'); select th.expect_error($q$select public.carpool_circle_join('ZZZZZZ')$q$, 'inconnu', 'mauvais code');
select th.check_true(public.carpool_circle_join(lower(current_setting('th.code'))) = 'Campus Bouaké', 'groupe rejoint'); select th.check_true((select circle = 'Campus Bouaké' and circle_kind = 'campus' from public.carpool_search('Abidjan', 'Bouaké', null, 1, null, '{}', 'groupes')), 'trajet du groupe visible'); select th.check_true((select code is null and people is null and members = 2 from public.carpool_my_circles()), 'un membre ne voit ni le code ni la liste');
select th.expect_error($q$select public.carpool_circle_leave(th.id('c'), th.u(1)::uuid)$q$, 'introuvable', 'un membre ne retire personne'); select th.as_user(th.u(1)); select public.carpool_circle_leave(th.id('c'), th.u(4)::uuid); select th.check_true((select code <> current_setting('th.code') from public.carpool_my_circles()), 'membre retiré : nouveau code');
select th.as_user(th.u(4)); select th.check_true((select count(*) from public.carpool_search('Abidjan', 'Bouaké') where vehicle is not null) = 0, 'ancien membre : trajet invisible'); select th.as_user(th.u(1)); select th.expect_error($q$select public.carpool_circle_close(th.id('c'))$q$, 'encore ouverts', 'groupe non fermable avec un trajet');

-- ===== Papiers expirés, signalement, suspension =====
reset role; update public.documents set expires_on = current_date - 1 where owner_id = th.u(1)::uuid and label = 'Assurance'; set role authenticated; select th.as_user(th.u(1)); select th.expect_error($q$select th.pub('Abidjan', 'Bouaké', 200)$q$, 'Assurance', 'assurance expirée : pas de publication'); select th.check_true((select about = 'CI 100' from public.doc_my_alerts() where label = 'Assurance'), 'rappel avec la plaque');
reset role; update public.documents set expires_on = current_date + 90, review = 'a_verifier' where owner_id = th.u(1)::uuid and label = 'Assurance'; set role authenticated; select th.as_user(th.u(1)); select th.check_true(th.pub('Abidjan', 'Bouaké', 200) = 1, 'assurance renouvelée en vérification : la conductrice continue');
select th.as_user(th.u(3)); select public.carpool_book(th.id('w'), 1); select th.last_book('bw', 3, 'w'); select public.carpool_send(th.id('w'), null, 'À demain'); reset role; select th.move('w', -2); set role authenticated;
select th.as_user(th.u(3)); select public.sec_report('covoiturage', th.id('bw'), 'absent', 'La conductrice n''est jamais venue'); select th.as_user(th.u(9)); select th.check_true((select count(*) from public.carpool_thread(th.id('w'), th.u(3)::uuid)) = 1, 'équipe : conversation lisible après un signalement');
select th.as_user(th.u(1)); select public.carpool_complete_trip(th.id('w')); reset role; select th.move('w', -30); set role authenticated; select th.as_user(th.u(1)); select th.check_true(public.carpool_release() = 0, 'signalement ouvert : argent toujours gardé');
reset role; select set_config('th.b3', th.bal(3)::text, false); select th.keep('inc', (select id from public.sec_incidents where object_id = th.id('bw'))); set role authenticated; select th.as_user(th.u(9)); select public.sec_decide(th.id('inc'), true, 6000, true, 'Absence confirmée'); select th.check_true(th.bal(3) = current_setting('th.b3')::bigint + 6000, 'absence confirmée : remboursée');
reset role; update public.profile_roles set status = 'suspendu' where profile_id = th.u(1)::uuid; set role authenticated; select th.as_user(th.u(2)); select th.check_true((select count(*) from public.carpool_search() where vehicle is not null) = 0, 'conductrice suspendue : trajets cachés');
reset role; select th.check_true((select bool_and(amount_fcfa = refunded_fcfa + driver_net_fcfa + commission_fcfa) from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id where t.driver_id = th.u(1)::uuid and b.status not in ('en_attente', 'confirmee')), 'aucun FCFA perdu ni créé');
set role anon; select th.as_user(null); select th.expect_error($q$select * from public.carpool_search()$q$, 'permission denied', 'visiteur : recherche fermée'); reset role;
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 17 PASSENT ==='; end $$;
