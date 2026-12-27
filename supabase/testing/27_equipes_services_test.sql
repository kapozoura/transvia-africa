-- Tests réels du Lot 28 (services suspendus, chauffeurs d'autocar, coursiers salariés).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000210' || n::text $$;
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
-- 1 Awa expéditrice, 2 patron, 3 coursier salarié moto, 4 coursier indépendant (Bouaké), 5 agent de gare, 6 autre patron, 7 chauffeur, 8 gestionnaire, 9 admin
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'eq' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225071111111' || n) from (values (1,'Awa Cliente'),(2,'Patron Equipe'),(3,'Sam Salarie'),(4,'Indy Pendant'),(5,'Agent Gare'),(6,'Autre Patron'),(7,'Chauffeur Car'),(8,'Gestion Naire'),(9,'Admin Equipe')) x(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
insert into public.profile_roles (profile_id, role, status) select th.u(n)::uuid, r::transvia_role, 'actif' from (values (2,'compagnie'),(4,'coursier'),(6,'compagnie')) x(n, r);
select public.wallet_post(th.u(1)::uuid, 500000, 'recharge_simulee', 'essai', null);
insert into public.bus_companies (id, owner_id, name) values (th.u(2)::uuid, th.u(2)::uuid, 'Cie Equipe'), (th.u(6)::uuid, th.u(6)::uuid, 'Cie Autre28');
insert into public.bus_staff (company_id, profile_id, role) values (th.u(2)::uuid, th.u(5)::uuid, 'gare'), (th.u(2)::uuid, th.u(8)::uuid, 'gestionnaire');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) select th.u(n)::uuid, th.u(2)::uuid, 'EQ' || n, 'Grand', 50, true from generate_series(1, 3) n;
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) select th.u(n)::uuid, th.u(2)::uuid, th.u(n)::uuid, o, d, now() + make_interval(hours => h), now() + make_interval(hours => h + 6), 6000 from (values (1,'Bouaké','Abidjan',72),(2,'Bouaké','Abidjan',96),(3,'Abidjan','Bouaké',72)) x(n, o, d, h);
create function th.legid(p_k text, p_kind text) returns uuid language sql security definer as $$ select id from public.colis_legs where parcel_id = th.id(p_k) and kind = p_kind order by created_at desc limit 1 $$;
create function th.leg(p_k text, p_kind text) returns public.colis_legs language sql security definer as $$ select l from public.colis_legs l where id = th.legid(p_k, p_kind) $$;
create function th.p(p_k text) returns public.colis_parcels language sql security definer as $$ select c from public.colis_parcels c where id = th.id(p_k) $$;
create function th.dom(p_zone text, p_h numeric, p_hour int default 10) returns jsonb language sql as $$ select jsonb_build_object('mode', 'domicile', 'zone', p_zone, 'address', 'Rue des Jardins 12', 'landmark', 'portail bleu', 'date', ((now() at time zone 'Africa/Abidjan') + make_interval(hours => p_h::int))::date, 'hour', p_hour) $$;
create function th.send(p_k text, p_dep int, p_w numeric, p_pick jsonb, p_deliv jsonb) returns void language sql as $$ select th.keep(p_k, public.colis_send(th.u(p_dep)::uuid, 'Koffi Destin', '0708091011', p_w, (case when p_w <= 5 then 'petit' when p_w <= 15 then 'moyen' else 'grand' end)::colis_size, 'standard', 'standard', 20000, true, p_pick, p_deliv)) $$;
grant execute on all functions in schema th to anon, authenticated;

create function th.seat(n int) returns jsonb language sql as $$ select jsonb_build_array(jsonb_build_object('seat', n, 'name', 'Test')) $$; grant execute on all functions in schema th to anon, authenticated;

-- ===== Services suspendus =====
set role authenticated; select th.as_user(th.u(1)); select th.expect_error($q$select public.svc_close('vtc', 'Essai de motif')$q$, 'Réservé à l''équipe', 'un client ne suspend rien'); select th.expect_error('select * from public.service_closures', 'permission denied', 'table fermée');
select th.as_user(th.u(9)); select th.expect_error($q$select public.svc_close('avion', 'Essai de motif')$q$, 'inconnu', 'service inconnu'); select th.expect_error($q$select public.svc_close('vtc', ' ')$q$, 'motif', 'motif obligatoire'); select th.expect_error($q$select public.svc_close('vtc', 'Essai de motif', now() - interval '1 hour')$q$, 'futur', 'réouverture passée refusée');
select public.svc_close(s, 'Entretien du service') from unnest(array['covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports']) s; select th.expect(2, 'service:autocar', 'Service suspendu : Autocar | Entretien du service | /autocar', 'la compagnie est prévenue'); select th.expect(4, 'service:colis', 'Service suspendu : Colis%', 'le coursier aussi');
select th.check_true(th.last(1, 'service:') is null, 'pas les clients'); select th.as_user(null); set role anon; select th.check_true((select count(*) = 7 from public.svc_closed()), 'un visiteur voit les suspensions'); set role authenticated;
select th.as_user(th.u(1)); select th.expect_error($q$select public.bus_book(th.u(3)::uuid, th.seat(1), 0)$q$, 'Service Autocar suspendu pour le moment : Entretien', 'autocar : achat refusé'); select th.expect_error($q$select public.vtc_book('Plateau', 'Cocody', 'eco')$q$, 'Service VTC suspendu', 'VTC : achat refusé');
select th.expect_error($q$select th.send('X', 3, 2, null, null)$q$, 'Service Colis suspendu', 'colis : envoi refusé'); select th.check_true(th.bal(1) = 500000, 'rien débité');
reset role; select th.check_true((select count(*) = 7 from pg_trigger where tgname = 'a_svc_guard'), 'les 7 services sont gardés'); set role authenticated;
select th.as_user(th.u(9)); select public.svc_open(s) from unnest(array['covoiturage', 'vtc', 'colis', 'fret', 'location', 'transports']) s; select th.expect_error($q$select public.svc_open('vtc')$q$, 'déjà ouvert', 'déjà ouvert'); select th.expect(4, 'service:colis', 'Service rouvert : Colis%', 'réouverture annoncée');
select public.svc_close('autocar', 'Route coupée au nord', now() + interval '1 hour'); select th.check_true((select until is not null and reason = 'Route coupée au nord' from public.svc_closed()), 'réouverture prévue affichée');
reset role; update public.service_closures set until = now() - interval '1 second'; select th.check_true((select count(*) = 0 from public.svc_closed()), 'à l''heure dite : rouvert sans rien faire'); select public.sys_tick(); select th.check_true((select count(*) = 0 from public.service_closures), 'puis rangé'); select th.expect(2, 'service:autocar', 'Service rouvert : Autocar%', 'et annoncé');
select th.check_true((select count(*) >= 9 from public.admin_log where actor_id = th.u(9)::uuid and action like 'service %'), 'tout est au journal'); set role authenticated;
select th.as_user(th.u(1)); select public.bus_book(th.u(3)::uuid, th.seat(1), 0); select th.check_true(th.bal(1) = 493500, 'achat de nouveau possible');

-- ===== Chauffeur d'autocar =====
select th.as_user(th.u(2)); select public.bus_add_driver('eq7@test.ci'); select th.check_true((select problem = 'Documents à déposer dans Mon compte' from public.bus_driver_cards()), 'la compagnie voit ce qui manque');
select th.expect_error($q$select public.bus_assign_driver(th.u(3)::uuid, th.u(7)::uuid)$q$, 'ne peut pas être affecté : Documents à déposer', 'sans dossier : pas d''affectation');
select th.as_user(th.u(7)); select th.check_true((select companies = 'Cie Equipe' and problem like 'Documents à déposer%' and trips = 0 from public.bus_my_driving()), 'le chauffeur aussi'); select th.expect_error($q$select public.request_role('chauffeur_autocar', array['Permis de conduire', 'Certificat médical'])$q$, 'pièce d''identité', 'identité d''abord');
reset role; insert into public.identity_checks (profile_id, doc_type, doc_number, status) values (th.u(7)::uuid, 'CNI', 'CI12345', 'verifie'); update public.profiles set id_verified = true where id = th.u(7)::uuid;
insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on) values (th.u(7)::uuid, 'role', 'chauffeur_autocar', 'Permis de conduire', th.u(7) || '/a', '', 0, current_date + 400), (th.u(7)::uuid, 'role', 'chauffeur_autocar', 'Certificat médical', th.u(7) || '/b', '', 0, current_date + 200);
set role authenticated; select public.request_role('chauffeur_autocar', array['Permis de conduire', 'Certificat médical']); select th.check_true((select problem = 'Documents en cours de vérification' from public.bus_my_driving()), 'dossier envoyé'); reset role; select th.check_true(public.doc_needs_expiry('Certificat médical'), 'le certificat médical a une date de fin'); set role authenticated;
select th.as_user(th.u(9)); select public.decide_role(th.u(7)::uuid, 'chauffeur_autocar', 'actif', null); select th.as_user(th.u(2)); select public.bus_assign_driver(th.u(3)::uuid, th.u(7)::uuid); select th.check_true((select driver_id = th.u(7)::uuid from public.bus_departures where id = th.u(3)::uuid), 'dossier validé : affecté');
reset role; update public.documents set expires_on = current_date - 1 where owner_id = th.u(7)::uuid and label = 'Certificat médical'; set role authenticated; select th.expect_error($q$select public.bus_assign_driver(th.u(1)::uuid, th.u(7)::uuid)$q$, 'expiré ou refusé', 'certificat expiré : pas de nouveau départ');
select th.as_user(th.u(7)); select public.bus_report_delay(th.u(3)::uuid, 10); select th.check_true((select delay_min = 10 from public.bus_departures where id = th.u(3)::uuid), 'mais son départ prévu continue');
reset role; update public.documents set review = 'a_verifier', expires_on = current_date + 300 where owner_id = th.u(7)::uuid and label = 'Certificat médical'; select th.check_true(public.bus_driver_problem(th.u(7)::uuid) is null, 'renouvelé, en vérification : il peut travailler');
update public.bus_booking_seats set boarded_at = now() where booking_id in (select id from public.bus_bookings where departure_id = th.u(3)::uuid); update public.bus_bookings set status = 'arrive' where departure_id = th.u(3)::uuid; update public.bus_departures set status = 'termine', departs_at = now() - interval '8 hours', arrives_at = now() - interval '2 hours' where id = th.u(3)::uuid;
create function th.bk() returns uuid language sql security definer as $$ select id from public.bus_bookings where departure_id = th.u(3)::uuid $$; grant execute on function th.bk() to authenticated; set role authenticated;
select th.as_user(th.u(1)); select th.check_true(public.bus_has_driver(th.bk()), 'ce voyage avait un chauffeur'); select th.expect_error($q$select public.bus_rate(th.bk(), 4, '', 6)$q$, 'Note de 1 à 5', 'note du chauffeur hors limites'); select public.bus_rate(th.bk(), 4, 'Bien', 5);
select th.expect(7, 'note-conduite:', 'Nouvelle note : 5 sur 5%/autocar/chauffeur', 'chauffeur prévenu de sa note'); select th.expect(2, 'note-autocar:', 'Nouvelle note : 4 sur 5%', 'compagnie de la sienne');
select th.as_user(th.u(7)); select th.check_true((select stars = 5 and ratings = 1 and trips = 1 and passengers = 1 and on_time = 1 and problem is null from public.bus_my_driving()), 'sa note et ses chiffres'); select th.as_user(th.u(2)); select th.check_true((select stars = 5 and trips = 1 from public.bus_driver_cards()), 'visibles par sa compagnie'); select th.as_user(th.u(6)); select th.check_true((select count(*) = 0 from public.bus_driver_cards()), 'pas par une autre');

-- ===== Coursiers salariés : équipe =====
select th.as_user(th.u(5)); select th.expect_error($q$select public.colis_staff_save('eq3@test.ci', null, 'Bouaké', 'moto', 'SAL1')$q$, 'propriétaire ou au gestionnaire', 'un agent n''embauche pas');
select th.as_user(th.u(8)); select th.expect_error($q$select public.colis_staff_save('rien@test.ci', null, 'Bouaké', 'moto', 'SAL1')$q$, 'Aucun compte', 'e-mail inconnu'); select public.colis_staff_save('eq3@test.ci', null, 'Bouaké', 'moto', 'sal1'); select th.expect(3, 'equipe:', '%Cie Equipe | /colis/coursier', 'le coursier est prévenu');
select th.as_user(th.u(6)); select th.expect_error($q$select public.colis_staff_save('eq3@test.ci', null, 'Bouaké', 'moto', 'SAL1')$q$, 'autre compagnie', 'une seule compagnie'); select th.expect_error($q$select public.colis_staff_remove(th.u(3)::uuid)$q$, 'introuvable', 'une autre compagnie ne le retire pas');
select th.as_user(th.u(1)); select th.send('A', 1, 5, th.dom('Commerce', 24), null); select th.check_true((th.leg('A', 'collecte')).kept_until is null, 'dossier du salarié incomplet : rien n''est réservé');
reset role; insert into public.profile_roles (profile_id, role, status) values (th.u(3)::uuid, 'coursier', 'actif'); set role authenticated;
select th.as_user(th.u(4)); select public.colis_courier_save('Bouaké', 'Commerce', 'camionnette', 'IND1'); select public.colis_courier_online(true);

-- Réservation de deux heures
select th.as_user(th.u(1)); select th.send('B', 1, 5, th.dom('Commerce', 24, 14), null); select th.send('C', 1, 6, th.dom('Koko', 24, 8), null); select th.send('D', 2, 16, th.dom('Koko', 24, 16), null);
select th.check_true((th.leg('B', 'collecte')).kept_until between now() + interval '119 minutes' and now() + interval '121 minutes', 'colis réservé 2 h à la compagnie'); select th.expect(5, 'mission:', 'Colis à mettre en tournée | Koko, Bouaké | /colis/tournees', 'l''agent de gare est prévenu'); select th.check_true(th.last(4, 'mission:') is null, 'l''indépendant n''est pas prévenu');
select th.as_user(th.u(4)); select th.check_true((select count(*) = 1 from public.colis_missions()), 'missions réservées invisibles'); select th.expect_error($q$select public.colis_take(th.legid('B', 'collecte'))$q$, 'réservée à la compagnie', 'et impossibles à prendre');
select th.as_user(th.u(5)); select th.check_true((select count(*) = 4 and count(net_fcfa) = 0 from public.colis_round_open()), 'l''agent voit les 4 colis, sans montant'); select th.as_user(th.u(8)); select th.check_true((select count(net_fcfa) = 4 from public.colis_round_open()), 'le gestionnaire voit les montants'); select th.as_user(th.u(6)); select th.check_true((select count(*) = 0 from public.colis_round_open()), 'une autre compagnie ne voit rien');

-- Tournée
select th.expect_error($q$select public.colis_round_assign(array[th.legid('B', 'collecte')], th.u(3)::uuid, null)$q$, 'introuvable', 'ni n''affecte'); select th.as_user(th.u(5)); select th.expect_error($q$select public.colis_round_assign(array[]::uuid[], th.u(3)::uuid, null)$q$, 'de 1 à 30', 'liste vide refusée');
select th.expect_error($q$select public.colis_round_assign(array[th.legid('B', 'collecte'), th.legid('C', 'collecte'), th.legid('D', 'collecte')], th.u(3)::uuid, null)$q$, 'Capacité dépassée', 'moto : 25 kg au plus'); select th.check_true((th.leg('B', 'collecte')).status = 'disponible', 'tout ou rien');
select th.check_true(public.colis_round_assign(array[th.legid('B', 'collecte'), th.legid('C', 'collecte'), th.legid('A', 'collecte')], th.u(3)::uuid, null) = 3, 'trois colis affectés'); select th.expect(3, 'tournee:', 'Votre tournée du % | 3 colis | /colis/coursier', 'le salarié reçoit sa tournée'); select th.expect(1, 'coursier:', 'Un coursier viendra%', 'la cliente est prévenue');
select th.check_true((th.leg('B', 'collecte')).round_day = ((now() at time zone 'Africa/Abidjan') + interval '24 hours')::date, 'le créneau du client décide du jour'); select th.expect_error($q$select public.colis_round_assign(array[th.legid('B', 'collecte')], th.u(3)::uuid, null)$q$, 'déjà confié', 'pas deux fois');
select public.colis_round_sort(th.u(3)::uuid, (th.leg('B', 'collecte')).round_day); select th.as_user(th.u(3)); select th.check_true((select array_agg(ref) = array[(th.p('C')).ref, (th.p('A')).ref, (th.p('B')).ref] and count(net_fcfa) = 0 from public.colis_my_missions()), 'ordre des créneaux, sans montant');
select th.as_user(th.u(5)); select public.colis_round_move(th.legid('B', 'collecte'), true); select th.as_user(th.u(3)); select th.check_true((select array_agg(ref) = array[(th.p('C')).ref, (th.p('B')).ref, (th.p('A')).ref] from public.colis_my_missions()), 'ordre changé par la gare');
select th.expect_error($q$select public.colis_untake(th.legid('B', 'collecte'))$q$, 'Demandez à votre compagnie', 'le salarié ne renonce pas seul'); select th.expect_error($q$select public.colis_round_drop(th.legid('B', 'collecte'))$q$, 'introuvable', 'ni ne change la tournée');
select th.as_user(th.u(5)); select public.colis_round_drop(th.legid('A', 'collecte')); select th.expect(3, 'mission:', 'Colis retiré de votre tournée%', 'retrait annoncé'); select th.check_true((th.leg('A', 'collecte')).courier_id is null and (th.leg('A', 'collecte')).company_id is null and (th.leg('A', 'collecte')).kept_until is not null, 'colis de nouveau libre, réservé');
select public.colis_round_release(th.legid('A', 'collecte')); select th.expect_error($q$select public.colis_round_release(th.legid('A', 'collecte'))$q$, 'déjà proposé', 'une seule fois'); select th.as_user(th.u(4)); select public.colis_take(th.legid('A', 'collecte')); select th.check_true((th.leg('A', 'collecte')).company_id is null, 'l''indépendant le prend');
select th.as_user(null); reset role; update public.colis_legs set kept_until = now() - interval '1 second' where id = th.legid('D', 'collecte'); delete from public.notifications where profile_id = th.u(4)::uuid; select public.sys_tick(); select th.check_true((th.leg('D', 'collecte')).kept_until is null, 'délai passé : réservation levée'); select th.expect(4, 'mission:', 'Colis à collecter | Koko%', 'les indépendants sont prévenus'); set role authenticated;

-- Collecte, dépôt en gare, paiement à la compagnie
select th.as_user(th.u(8)); select th.expect_error($q$select public.colis_staff_remove(th.u(3)::uuid)$q$, 'encore des colis', 'pas de départ avec des colis'); select th.expect_error($q$select public.colis_staff_save(null, th.u(3)::uuid, 'Abidjan', 'moto', 'SAL1')$q$, 'encore des colis', 'ni de changement de ville'); select public.colis_staff_active(th.u(3)::uuid, false);
select th.as_user(th.u(5)); select th.expect_error($q$select public.colis_round_assign(array[th.legid('D', 'collecte')], th.u(3)::uuid, null)$q$, 'en congé', 'en congé : pas de nouvelle tournée'); select th.as_user(th.u(8)); select public.colis_staff_active(th.u(3)::uuid, true);
select th.as_user(th.u(3)); select public.colis_pick(th.legid('B', 'collecte'), (th.p('B')).sender_code, 5); select th.as_user(th.u(5)); select public.colis_receive(th.u(1)::uuid, (th.p('B')).ref, 5);
select th.check_true(th.bal(3) = 0 and th.bal(2) = 880, 'la compagnie reçoit la course, pas le salarié'); select th.check_true((th.leg('B', 'collecte')).commission_fcfa = 120, 'commission de Transvia inchangée');
select th.as_user(th.u(3)); select th.check_true((select missions = 1 and net_fcfa = 0 from public.colis_courier_stats() where period = 'Total'), 'ses missions comptent, sans gain affiché');
select th.as_user(th.u(5)); select th.check_true((select done = 1 and open = 1 and failed = 0 from public.colis_staff_list()), 'classement de l''équipe'); select th.check_true((select count(*) = 2 and count(done_at) = 1 from public.colis_round_list((th.leg('B', 'collecte')).round_day)), 'tournée du jour, faits et à faire');
select th.as_user(th.u(1)); select public.colis_cancel(th.id('C')); select th.check_true(th.bal(2) = 880 + 660, 'annulation tardive : l''indemnité va à la compagnie'); select th.check_true((select company = 'Cie Equipe' and problem is null from public.colis_my_job()) is null, 'une cliente n''a pas d''employeur');
select th.as_user(th.u(3)); select th.check_true((select company = 'Cie Equipe' and plate = 'SAL1' and problem is null from public.colis_my_job()), 'le salarié voit son employeur');

-- Livraison à Bouaké : départ 3 déjà terminé, on crée un départ arrivé
reset role; insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) values (th.u(4)::uuid, th.u(2)::uuid, th.u(3)::uuid, 'Abidjan', 'Bouaké', now() + interval '30 hours', now() + interval '36 hours', 6000); set role authenticated;
select th.as_user(th.u(1)); select th.send('L', 4, 4, null, th.dom('Commerce', 60, 10)); select th.as_user(th.u(5)); select public.colis_receive(th.u(4)::uuid, (th.p('L')).ref, 4); select th.expect_error($q$select public.colis_round_assign(array[th.legid('L', 'livraison')], th.u(3)::uuid, null)$q$, 'déjà confié', 'pas avant l''arrivée de l''autocar');
reset role; update public.bus_departures set status = 'en_route' where id = th.u(4)::uuid; update public.bus_departures set status = 'termine' where id = th.u(4)::uuid; set role authenticated; select th.check_true((th.leg('L', 'livraison')).kept_until is not null, 'à l''arrivée : réservé à la compagnie');
select th.as_user(th.u(5)); select public.colis_check_arrival(th.u(4)::uuid, (th.p('L')).ref, 'bon', 'A1'); select public.colis_round_assign(array[th.legid('L', 'livraison')], th.u(3)::uuid, null); select public.colis_hand_over(th.legid('L', 'livraison')); select th.expect_error($q$select public.colis_round_drop(th.legid('L', 'livraison'))$q$, 'entre les mains', 'colis remis : plus de retrait');
select th.as_user(th.u(3)); select public.colis_leg_deliver(th.legid('L', 'livraison'), (th.p('L')).otp); select th.check_true(th.bal(3) = 0 and (th.p('L')).status = 'livre', 'livré, salarié non crédité'); select th.as_user(th.u(5)); select th.check_true((select slotted = 1 and on_time = 1 from public.colis_staff_list()), 'livré à l''heure');
select th.as_user(th.u(8)); select public.colis_staff_remove(th.u(3)::uuid); select th.as_user(th.u(1)); select th.send('Z', 2, 2, th.dom('Koko', 48), null); select th.check_true((th.leg('Z', 'collecte')).kept_until is null, 'plus de salarié : les indépendants tout de suite');

-- ===== Droits =====
select th.expect_error('select * from public.colis_staff', 'permission denied', 'table des salariés fermée'); select th.expect_error($q$select public.bus_driver_problem(th.u(7)::uuid)$q$, 'permission denied', 'fonctions internes fermées'); select th.as_user(null); set role anon; select th.expect_error('select * from public.colis_round_open()', 'permission denied', 'rien pour un visiteur');
reset role; select th.check_true((select string_agg(distinct p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'execute') and p.prorettype <> 'trigger'::regtype) = 'colis_track,fret_track,growth_visit,sec_shared,sup_create,svc_closed,tp_passages,tp_plan,tp_visible,vis_goods,vis_rentals,vis_trips,vis_vtc', 'fonctions ouvertes aux visiteurs : la liste prévue, plus les services suspendus');
select th.check_true((select sum(balance_fcfa) from public.wallets where profile_id::text like '%00000000210_') = (select sum(amount_fcfa) from public.wallet_entries where profile_id::text like '%00000000210_'), 'comptes justes');
drop schema th cascade;
select '=== LOT 28 : TOUS LES CONTRÔLES PASSENT ===' as resultat;
