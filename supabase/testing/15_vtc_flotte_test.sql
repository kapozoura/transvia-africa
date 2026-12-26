-- Tests réels du Lot 15 (VTC complet et flotte).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000151' || n::text $$;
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
create function th.ride(p_k text) returns public.vtc_rides language sql security definer as $$ select r from public.vtc_rides r where id = th.id(p_k) $$;
create function th.when_(p_k text, p_min int) returns void language sql security definer as $$ update public.vtc_rides set scheduled_at = now() + make_interval(mins => p_min) where id = th.id(p_k) $$;
create function th.pin(p_k text) returns text language sql security definer as $$ select pin from public.vtc_rides where id = th.id(p_k) $$;
grant execute on all functions in schema th to anon, authenticated;

-- 1 passagère, 2 patron de flotte (ne conduit pas), 3 chauffeur salarié, 4 chauffeur indépendant, 5 curieux, 6 second passager, 7 autre patron, 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'flo' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507333333' || n)
from (values (1,'Awa Cliente'),(2,'Patron Flotte'),(3,'Seydou Salarie'),(4,'Issa Independant'),(5,'Curieux'),(6,'Bintou Cliente'),(7,'Autre Patron'),(9,'Admin Quinze')) x(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
insert into public.profile_roles (profile_id, role, status) select th.u(n)::uuid, r::transvia_role, 'actif' from (values (2,'flotte_vtc'),(7,'flotte_vtc'),(3,'chauffeur_vtc'),(4,'chauffeur_vtc')) x(n, r);
select public.wallet_post(th.u(1)::uuid, 500000, 'recharge_simulee', 'essai', null), public.wallet_post(th.u(6)::uuid, 100000, 'recharge_simulee', 'essai', null);
insert into public.vtc_vehicles (id, owner_id, plate, model, category, approved) values (th.u(2)::uuid, th.u(2)::uuid, 'FLO1', 'Corolla', 'confort', true), (th.u(3)::uuid, th.u(2)::uuid, 'FLO2', 'Hiace', 'xl', true),
  (th.u(4)::uuid, th.u(4)::uuid, 'IND1', 'Camry', 'confort', true), (th.u(7)::uuid, th.u(7)::uuid, 'AUT1', 'Autre', 'confort', true);

-- ===== Prix, arrêts, contrôles de réservation =====
set role authenticated; select th.as_user(th.u(1));
select th.check_true((select q.price_fcfa = o.price_fcfa and q.distance_km = o.distance_km from public.vtc_quote_trip('Plateau','Cocody') q join public.vtc_quote('Plateau','Cocody') o using (category) where category = 'confort'), 'sans arrêt : le prix ne change pas');
select th.check_true((select a.distance_km = b.distance_km + c.distance_km from public.vtc_quote_trip('Plateau','Cocody','{Adjamé}') a, public.vtc_quote('Plateau','Adjamé') b, public.vtc_quote('Adjamé','Cocody') c where a.category = 'eco' and b.category = 'eco' and c.category = 'eco'), 'arrêt : distance additionnée');
select th.expect_error($q$select public.vtc_quote_trip('Plateau','Cocody','{Adjamé,Abobo,Angré}')$q$, 'Deux arrêts maximum', 'trois arrêts refusés');
select th.expect_error($q$select public.vtc_quote_trip('Plateau','Cocody','{Plateau}')$q$, 'même quartier', 'arrêt au départ refusé');
select th.expect_error($q$select public.vtc_quote_trip('Plateau','Cocody','{Lune}')$q$, 'Zone inconnue', 'arrêt inconnu refusé');
select th.expect_error($q$select public.vtc_book('Plateau','Cocody','confort','{}', now() + interval '20 minutes')$q$, '45 minutes', 'trop proche');
select th.expect_error($q$select public.vtc_book('Plateau','Cocody','confort','{}', now() + interval '40 days')$q$, '30 jours', 'trop loin');
select th.expect_error($q$select public.vtc_book('Plateau','Cocody','confort','{}', null, 'Maman')$q$, 'téléphone', 'proche sans téléphone');
select th.expect_error($q$select public.vtc_book('Plateau','Cocody','confort','{}', null, null, '0707070707')$q$, 'nom de la personne', 'proche sans nom');
select th.expect_error($q$select public.vtc_price_km(3, 'eco')$q$, 'permission denied', 'fonctions internes fermées');

-- ===== Flotte et affectation =====
select th.as_user(th.u(5)); select th.expect_error($q$select public.vtc_fleet_save('Pirate')$q$, 'Rôle Entrepreneur', 'sans rôle : pas de flotte');
select th.as_user(th.u(2));
select th.expect_error($q$select public.vtc_assign(th.u(2)::uuid, 'flo3@test.ci', 40)$q$, 'nom à votre flotte', 'flotte sans nom');
select public.vtc_fleet_save('Lagune Flotte');
select th.expect_error($q$select public.vtc_assign(th.u(7)::uuid, 'flo3@test.ci', 40)$q$, 'introuvable', 'véhicule d''un autre');
select th.expect_error($q$select public.vtc_assign(th.u(2)::uuid, 'flo5@test.ci', 40)$q$, 'Aucun chauffeur VTC', 'personne sans rôle chauffeur');
select th.expect_error($q$select public.vtc_assign(th.u(2)::uuid, 'flo3@test.ci', 140)$q$, '0 à 100', 'part impossible');
select public.vtc_assign(th.u(2)::uuid, 'FLO3@test.ci', 40);
select th.expect(3, 'affectation:', 'Une flotte vous propose%Lagune Flotte%FLO1%40 %', 'chauffeur prévenu de la proposition');
select th.expect_error($q$select public.vtc_assign(th.u(2)::uuid, 'flo4@test.ci', 40)$q$, 'déjà un chauffeur', 'un seul chauffeur par véhicule');
select th.expect_error($q$select public.vtc_set_online(true, th.u(2)::uuid, 'Plateau')$q$, 'Rôle Chauffeur VTC', 'le patron sans rôle chauffeur ne conduit pas');
select th.as_user(th.u(3));
select th.expect_error($q$select public.vtc_set_online(true, th.u(2)::uuid, 'Plateau')$q$, 'véhicule approuvé', 'proposition non acceptée : pas encore en ligne');
select th.keep('a', (select assignment_id from public.vtc_my_vehicles() where plate = 'FLO1'));
select th.as_user(th.u(4)); select th.expect_error(format($q$select public.vtc_assignment_answer(%L, true)$q$, th.id('a')), 'introuvable', 'un autre ne répond pas à sa place');
select th.as_user(th.u(3)); select public.vtc_assignment_answer(th.id('a'), true);
select th.expect(2, 'affectation:', 'Chauffeur affecté | Seydou%', 'patron prévenu');
select th.check_true((select fleet = 'Lagune Flotte' and driver_share = 40 and problem is null and not mine from public.vtc_my_vehicles()), 'véhicule de la flotte utilisable');
select public.vtc_set_online(true, th.u(2)::uuid, 'Plateau');

-- ===== Course immédiate avec arrêt, pour un proche, dans un véhicule de flotte =====
select th.as_user(th.u(1)); select set_config('th.b0', th.bal(1)::text, false);
select th.keep('r1', public.vtc_book('Plateau','Cocody','confort','{Adjamé}', null, 'Maman Rose', '07 07 07 07 07'));
select th.expect(3, 'offre-vtc:', 'Nouvelle course VTC | Plateau → Adjamé → Cocody%', 'offre avec les arrêts');
select th.expect_error($q$select public.vtc_book('Plateau','Cocody','eco')$q$, 'déjà une course', 'une seule course immédiate');
select th.expect_error($q$select passenger_phone from public.vtc_rides$q$, 'permission denied', 'téléphone du proche illisible directement');
select th.expect_error($q$select driver_share from public.vtc_rides$q$, 'permission denied', 'part du chauffeur illisible directement');
select th.as_user(th.u(3));
select th.check_true((select stops = '{Adjamé}' and net_fcfa = round((price_fcfa - round(price_fcfa * 0.08)) * 0.4) from public.vtc_open_requests()), 'le chauffeur voit les arrêts et son vrai gain');
select public.vtc_accept(th.id('r1'));
select th.check_true((select traveller = 'Maman Rose' and phone = '0707070707' and driver_name = 'Seydou' from public.vtc_ride_card(th.id('r1'))), 'chauffeur : nom et téléphone du proche');
select th.as_user(th.u(5)); select th.check_true((select count(*) from public.vtc_ride_card(th.id('r1'))) = 0, 'un tiers ne voit rien');
select th.as_user(th.u(1)); select set_config('th.tok', public.sec_share('vtc', th.id('r1')), false);
select th.as_user(null); set role anon; select th.check_true((select traveller = 'Maman' from public.sec_shared(current_setting('th.tok'))), 'trajet partagé : prénom de la personne transportée'); set role authenticated;
select th.as_user(th.u(2)); select th.expect_error(format($q$select public.vtc_assignment_end(%L)$q$, th.id('a')), 'en cours', 'pas de retrait pendant une course');
select th.expect_error($q$select public.vtc_set_paused(th.u(2)::uuid, true)$q$, 'en cours', 'pas d''immobilisation pendant une course');
select th.as_user(th.u(3)); select public.vtc_arrive(th.id('r1')); select public.vtc_start(th.id('r1'), th.pin('r1')); select public.vtc_complete(th.id('r1'));
select th.check_true((select driver_net_fcfa + fleet_net_fcfa + commission_fcfa = price_fcfa and commission_fcfa = round(price_fcfa * 0.08) and driver_net_fcfa = round((price_fcfa - commission_fcfa) * 0.4) and ended_at is not null from th.ride('r1')), 'partage exact : commission + chauffeur + patron = prix');
select th.check_true(th.bal(3) = (th.ride('r1')).driver_net_fcfa and th.bal(2) = (th.ride('r1')).fleet_net_fcfa, 'Wallet du chauffeur et du patron crédités');
select th.check_true((select phone is null from public.vtc_ride_card(th.id('r1'))), 'après la course, le téléphone du proche n''est plus visible');

-- ===== Objets perdus =====
select th.as_user(th.u(5)); select th.expect_error(format($q$select public.vtc_lost_declare(%L, 'Sac noir')$q$, th.id('r1')), 'introuvable', 'objet : seulement le passager');
select th.as_user(th.u(1)); select public.vtc_lost_declare(th.id('r1'), 'Sac noir en cuir'); select th.keep('o', (select id from public.vtc_lost_items));
select th.expect(3, 'objet:', 'Objet oublié%Sac noir%', 'chauffeur prévenu de l''objet');
select th.as_user(th.u(3)); select th.expect_error(format($q$select public.vtc_lost_answer(%L, true, ' ')$q$, th.id('o')), 'où et quand', 'trouvé : lieu obligatoire');
select public.vtc_lost_answer(th.id('o'), false, null); select public.vtc_lost_answer(th.id('o'), true, 'Gare d''Adjamé demain 10 h');
select th.expect(1, 'objet:', 'Votre objet est retrouvé%Adjamé%', 'passagère prévenue');
select th.expect_error(format($q$select public.vtc_lost_returned(%L)$q$, th.id('o')), 'introuvable', 'le chauffeur ne clôture pas');
select th.as_user(th.u(1)); select public.vtc_lost_returned(th.id('o')); select th.expect(3, 'objet:', 'Objet rendu%', 'objet rendu');
select th.as_user(th.u(5)); select th.check_true((select count(*) from public.vtc_lost_items) = 0, 'objets invisibles pour un tiers');

-- ===== Remboursement par l'équipe : reprise partagée =====
select th.as_user(th.u(1)); select public.sec_report('vtc', th.id('r1'), 'comportement', 'Conduite trop rapide sur le pont'); reset role;
select th.keep('inc', (select id from public.sec_incidents where object_id = th.id('r1')));
select set_config('th.d', (th.ride('r1')).driver_net_fcfa::text, false), set_config('th.f', (th.ride('r1')).fleet_net_fcfa::text, false);
set role authenticated; select th.as_user(th.u(9)); select public.sec_decide(th.id('inc'), true, 1000, true, 'Vitesse confirmée');
select th.check_true((select driver_net_fcfa = current_setting('th.d')::int - 400 and fleet_net_fcfa = current_setting('th.f')::int - 600 from th.ride('r1')) and th.bal(3) = current_setting('th.d')::int - 400 and th.bal(2) = current_setting('th.f')::int - 600, 'reprise de 1 000 : 400 au chauffeur, 600 au patron');

-- ===== Course programmée =====
select th.as_user(th.u(3)); select public.vtc_set_online(false, null, null);
select th.as_user(th.u(1)); select set_config('th.b1', th.bal(1)::text, false);
select th.keep('p1', public.vtc_book('Marcory','Riviera','confort','{}', now() + interval '5 hours'));
select th.expect(4, 'offre-vtc:', 'Course programmée à prendre%', 'programmée : chauffeurs hors ligne prévenus'); select th.expect(3, 'offre-vtc:', 'Course programmée%', 'programmée : salarié prévenu');
select th.check_true(th.last(2, 'offre-vtc') is null, 'programmée : pas le patron qui ne conduit pas');
select th.keep('p2', public.vtc_book('Riviera','Plateau','confort','{}', now() + interval '5 hours 10 minutes'));
select th.as_user(th.u(4));
select th.check_true((select count(*) = 2 and min(plate) = 'IND1' from public.vtc_open_scheduled()), 'indépendant : deux courses à prendre');
select th.check_true((select count(*) from public.vtc_open_requests()) = 0, 'programmée : absente des demandes immédiates');
select th.expect_error(format($q$select public.vtc_accept_scheduled(%L, th.u(2)::uuid)$q$, th.id('p1')), 'véhicule approuvé', 'véhicule d''une flotte non confié');
select public.vtc_accept_scheduled(th.id('p1'), th.u(4)::uuid);
select th.expect(1, 'vtc:', 'Chauffeur trouvé pour votre course programmée%', 'passagère prévenue');
select th.expect_error(format($q$select public.vtc_accept_scheduled(%L, th.u(4)::uuid)$q$, th.id('p2')), 'créneau', 'deux courses qui se chevauchent refusées');
select th.check_true((select count(*) from public.vtc_open_scheduled()) = 0, 'le chevauchement n''est plus proposé');
select th.expect_error(format($q$select public.vtc_launch(%L)$q$, th.id('p1')), 'Trop tôt', 'départ trop tôt');
select th.expect_error(format($q$select public.vtc_arrive(%L)$q$, th.id('p1')), 'pas à cette étape', 'pas arrivé avant d''être parti');
-- désistement assez tôt : remise en vente
select th.check_true(public.vtc_driver_cancel(th.id('p1')), 'désistement à 5 h : remise en vente');
select th.expect(1, 'vtc:', 'Votre chauffeur s''est désisté%', 'passagère prévenue du désistement');
select th.check_true((select status = 'demande' and driver_id is null and refunded_fcfa = 0 from public.vtc_rides where id = th.id('p1')) is not false and (th.ride('p1')).status = 'demande', 'course de nouveau disponible');
-- le salarié la prend
select th.as_user(th.u(3)); select public.vtc_accept_scheduled(th.id('p1'), th.u(2)::uuid);
select th.as_user(th.u(1)); select th.check_true(public.vtc_cancel_fee(th.id('p1')) = 0, 'annulation gratuite à plus de 2 h'); reset role;
select th.when_('p1', 100); set role authenticated; select th.as_user(th.u(1)); select th.check_true(public.vtc_cancel_fee(th.id('p1')) = 500, 'annulation à 500 FCFA à moins de 2 h');
select th.as_user(th.u(5)); select th.check_true(public.vtc_cancel_fee(th.id('p1')) is null, 'frais invisibles pour un tiers');
-- rappel une heure avant
reset role; select th.when_('p1', 50); set role authenticated; select th.as_user(th.u(5)); select public.vtc_sweep();
select th.expect(3, 'rappel-vtc:', 'Course programmée bientôt%Je pars%', 'rappel au chauffeur');
-- la passagère peut commander une course immédiate en plus
select th.as_user(th.u(1)); select th.keep('r2', public.vtc_book('Plateau','Cocody','eco')); select public.vtc_cancel_ride(th.id('r2'));
select th.as_user(th.u(3)); select public.vtc_launch(th.id('p1')); select th.expect(1, 'vtc:', 'Un chauffeur arrive%', 'départ du chauffeur annoncé');
reset role; select th.check_true((select departs_at <= now() from public.sec_trip('vtc', th.id('p1'), th.u(1)::uuid)), 'sécurité : trajet considéré en cours'); set role authenticated;
select public.vtc_arrive(th.id('p1')); select th.expect_error(format($q$select public.vtc_start(%L, 'zzzz')$q$, th.id('p1')), 'incorrect', 'code faux refusé'); select public.vtc_start(th.id('p1'), th.pin('p1')); select public.vtc_complete(th.id('p1'));
-- p2 sans chauffeur : remboursée
reset role; select th.when_('p2', 10); set role authenticated; select th.as_user(th.u(1)); select public.vtc_sweep();
select th.check_true((select status = 'expiree' and refunded_fcfa = price_fcfa from public.vtc_rides where id = th.id('p2')) and th.bal(1) = current_setting('th.b1')::bigint - (th.ride('p1')).price_fcfa, 'sans chauffeur 15 min avant : remboursée, seule la course faite est payée');
-- chauffeur pas parti
select th.keep('p3', public.vtc_book('Marcory','Riviera','confort','{}', now() + interval '5 hours')); select th.as_user(th.u(4)); select public.vtc_accept_scheduled(th.id('p3'), th.u(4)::uuid);
reset role; select th.when_('p3', -20); set role authenticated; select th.as_user(th.u(1)); select public.vtc_sweep();
select th.check_true((select status = 'annulee_chauffeur' and refunded_fcfa = price_fcfa from public.vtc_rides where id = th.id('p3')), 'chauffeur pas parti : remboursement intégral');
select th.expect(4, 'vtc:', 'Course programmée perdue%', 'chauffeur informé'); select th.expect(1, 'vtc:', 'Le chauffeur a annulé%', 'passagère informée');
select th.as_user(th.u(4)); select th.check_true((select drops = 2 and rides = 0 from public.vtc_driver_stats() where period = 'Total'), 'désistements comptés');

-- ===== Le patron retire ou immobilise : les courses programmées passent à d'autres =====
select th.as_user(th.u(1)); select th.keep('p4', public.vtc_book('Marcory','Riviera','confort','{}', now() + interval '6 hours'));
select th.as_user(th.u(3)); select public.vtc_accept_scheduled(th.id('p4'), th.u(2)::uuid); select public.vtc_set_online(true, th.u(2)::uuid, 'Plateau');
select th.as_user(th.u(7)); select th.expect_error($q$select public.vtc_set_paused(th.u(2)::uuid, true)$q$, 'introuvable', 'un autre patron ne touche pas à mes véhicules');
select th.as_user(th.u(2)); select th.check_true(public.vtc_set_paused(th.u(2)::uuid, true) = 1, 'immobilisation : une course remise en vente');
select th.check_true((select paused and not online from public.vtc_fleet_vehicles(current_date - 30, current_date) where plate = 'FLO1'), 'véhicule immobilisé et hors ligne');
select th.expect(3, 'vtc:', 'Course programmée retirée%', 'salarié prévenu');
select th.as_user(th.u(3)); select th.expect_error($q$select public.vtc_set_online(true, th.u(2)::uuid, 'Plateau')$q$, 'immobilisé', 'véhicule immobilisé : pas en ligne');
select th.check_true((select drops = 0 from public.vtc_driver_stats() where period = 'Total'), 'décision du patron : pas un désistement du salarié');
select th.as_user(th.u(2)); select public.vtc_set_paused(th.u(2)::uuid, false);

-- ===== Papiers du véhicule de flotte : ceux du patron =====
reset role; insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review) values (th.u(2)::uuid, 'vehicule', th.u(2), 'Assurance', th.u(2) || '/x15.pdf', 'application/pdf', 10, current_date - 1, 'initial');
set role authenticated; select th.as_user(th.u(3)); select th.expect_error($q$select public.vtc_set_online(true, th.u(2)::uuid, 'Plateau')$q$, 'Assurance', 'assurance du patron expirée : salarié bloqué');
reset role; update public.documents set expires_on = current_date + 100 where owner_id = th.u(2)::uuid; update public.documents set review = 'a_verifier' where owner_id = th.u(2)::uuid; set role authenticated;
select th.as_user(th.u(3)); select public.vtc_set_online(true, th.u(2)::uuid, 'Plateau'); select public.vtc_set_online(false, null, null);
select th.check_true(true, 'document renouvelé en cours de vérification : le salarié continue');
-- flotte suspendue
reset role; update public.profile_roles set status = 'suspendu' where profile_id = th.u(2)::uuid; set role authenticated; select th.as_user(th.u(3));
select th.expect_error($q$select public.vtc_set_online(true, th.u(2)::uuid, 'Plateau')$q$, 'suspendue', 'flotte suspendue : véhicules arrêtés');
reset role; update public.profile_roles set status = 'actif' where profile_id = th.u(2)::uuid; set role authenticated;

-- ===== Entretien et chiffres =====
select th.as_user(th.u(7)); select th.expect_error($q$select public.vtc_maint_add(th.u(2)::uuid, 'vidange', current_date, 1, '')$q$, 'introuvable', 'entretien : véhicule d''un autre');
select th.as_user(th.u(2)); select public.vtc_maint_add(th.u(2)::uuid, 'vidange', current_date + 3, 15000, 'Garage'); select th.keep('m', (select id from public.vtc_maint_list()));
select th.check_true((select maintenance_fcfa = 0 from public.vtc_fleet_vehicles(current_date - 30, current_date) where plate = 'FLO1'), 'entretien prévu : pas encore déduit');
select th.as_user(th.u(7)); select th.expect_error(format($q$select public.vtc_maint_done(%L, current_date, 0)$q$, th.id('m')), 'introuvable', 'entretien d''un autre'); select th.expect_error(format($q$select public.vtc_maint_delete(%L)$q$, th.id('m')), 'introuvable', 'suppression par un autre');
select th.as_user(th.u(2)); select public.vtc_maint_done(th.id('m'), current_date, 18000);
select th.check_true((select rides = 2 and maintenance_fcfa = 18000 and driver_name = 'Seydou Salarie' and driver_share = 40
  and owner_fcfa = (th.ride('r1')).fleet_net_fcfa + (th.ride('p1')).fleet_net_fcfa and drivers_fcfa = (th.ride('r1')).driver_net_fcfa + (th.ride('p1')).driver_net_fcfa from public.vtc_fleet_vehicles(current_date - 30, current_date) where plate = 'FLO1'), 'chiffres du véhicule exacts');
select th.check_true((select rides = 2 and drops = 0 and plates = 'FLO1' and phone is not null from public.vtc_fleet_drivers(current_date - 30, current_date)), 'performance du chauffeur');
select th.check_true((select count(*) = 2 and sum(owner_fcfa) = (select sum(owner_fcfa) from public.vtc_fleet_vehicles(current_date - 30, current_date)) from public.vtc_fleet_rides(current_date - 30, current_date)), 'relevé = tableau');
select th.check_true((select count(*) from public.vtc_fleet_rides(current_date - 30, current_date - 5)) = 0, 'période respectée');
select th.as_user(th.u(7)); select th.check_true((select count(*) from public.vtc_fleet_rides(current_date - 30, current_date)) = 0 and (select count(*) = 1 from public.vtc_fleet_vehicles(current_date - 30, current_date)), 'une flotte ne voit pas l''autre');
select th.as_user(th.u(3)); select th.check_true((select waiting = 1 from public.vtc_demand() where zone = 'Marcory'), 'demande par quartier');
select th.as_user(th.u(5)); select th.check_true((select count(*) from public.vtc_demand()) = 0, 'demande : réservée aux chauffeurs');
select th.expect_error($q$select * from public.vtc_assignments$q$, 'permission denied', 'affectations fermées');

-- ===== Fin d'affectation, propre course, indépendant sans partage =====
select th.as_user(th.u(5)); select th.expect_error(format($q$select public.vtc_assignment_end(%L)$q$, th.id('a')), 'introuvable', 'un tiers ne termine pas l''affectation');
select th.as_user(th.u(3)); select public.vtc_assignment_end(th.id('a')); select th.expect(2, 'affectation:', 'Fin d''affectation%', 'patron prévenu du départ');
select th.check_true((select count(*) from public.vtc_my_vehicles()) = 0, 'plus de véhicule');
select th.as_user(th.u(1)); select public.vtc_cancel_ride(th.id('p4')); reset role; select public.wallet_post(th.u(4)::uuid, 50000, 'recharge_simulee', 'essai', null); set role authenticated;
select th.as_user(th.u(4)); select public.vtc_set_online(true, th.u(4)::uuid, 'Plateau'); select th.keep('own', public.vtc_book('Plateau','Cocody','confort'));
select th.expect_error(format($q$select public.vtc_accept(%L)$q$, th.id('own')), 'propre course', 'pas sa propre course'); select public.vtc_cancel_ride(th.id('own'));
select set_config('th.i0', th.bal(4)::text, false);
select th.as_user(th.u(6)); select th.keep('r3', public.vtc_request('Plateau','Cocody','confort')); select th.as_user(th.u(4)); select public.vtc_accept(th.id('r3')); select public.vtc_arrive(th.id('r3')); select public.vtc_start(th.id('r3'), th.pin('r3')); select public.vtc_complete(th.id('r3'));
select th.check_true((select fleet_net_fcfa = 0 and driver_net_fcfa = price_fcfa - commission_fcfa from th.ride('r3')) and th.bal(4) = current_setting('th.i0')::bigint + (th.ride('r3')).driver_net_fcfa, 'indépendant : tout le net pour lui');
reset role;
-- l'argent : tout ce qui est sorti des passagers est réparti ou rendu
select th.check_true((select bool_and(price_fcfa + 0 = refunded_fcfa + driver_net_fcfa + fleet_net_fcfa + commission_fcfa) from public.vtc_rides where passenger_id in (th.u(1)::uuid, th.u(4)::uuid, th.u(6)::uuid) and status not in ('demande') and id <> th.id('r1')), 'aucun FCFA perdu ni créé');
select th.check_true((select price_fcfa = refunded_fcfa + driver_net_fcfa + fleet_net_fcfa + commission_fcfa from th.ride('r1')), 'même après une reprise');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 15 PASSENT ==='; end $$;
