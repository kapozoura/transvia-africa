-- Tests réels du Lot 16 (Colis à domicile).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000161' || n::text $$;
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
create function th.p(p_k text) returns public.colis_parcels language sql security definer as $$ select c from public.colis_parcels c where id = th.id(p_k) $$;
create function th.leg(p_k text, p_kind text) returns public.colis_legs language sql security definer as $$ select l from public.colis_legs l where parcel_id = th.id(p_k) and kind = p_kind order by created_at desc limit 1 $$;
create function th.legid(p_k text, p_kind text) returns uuid language sql security definer as $$ select id from public.colis_legs where parcel_id = th.id(p_k) and kind = p_kind order by created_at desc limit 1 $$;
create function th.dom(p_zone text, p_h numeric, p_hour int default 10) returns jsonb language sql as $$ select jsonb_build_object('mode', 'domicile', 'zone', p_zone, 'address', 'Rue des Jardins 12', 'landmark', 'portail bleu', 'date', ((now() at time zone 'Africa/Abidjan') + make_interval(hours => p_h::int))::date, 'hour', p_hour) $$;
create function th.photo(p_name text) returns void language sql as $$ insert into storage.objects (bucket_id, name) values ('colis', p_name) $$;
grant execute on all functions in schema th to anon, authenticated;

-- 1 expéditrice, 2 patron compagnie, 3 coursier moto, 4 coursier camionnette, 5 relais Abidjan, 6 relais Bouaké, 7 curieux, 8 agent de gare, 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'dom' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507444444' || n)
from (values (1,'Awa Expeditrice'),(2,'Patron Cie'),(3,'Moussa Moto'),(4,'Karim Camionnette'),(5,'Boutique Cocody'),(6,'Station Bouake'),(7,'Curieux'),(8,'Agent Gare'),(9,'Admin Seize')) x(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
insert into public.profile_roles (profile_id, role, status) select th.u(n)::uuid, r::transvia_role, 'actif' from (values (2,'compagnie'),(3,'coursier'),(4,'coursier'),(5,'point_relais'),(6,'point_relais')) x(n, r);
select public.wallet_post(th.u(1)::uuid, 500000, 'recharge_simulee', 'essai', null);
insert into public.bus_companies (id, owner_id, name, address) values (th.u(2)::uuid, th.u(2)::uuid, 'Cie Seize', 'Gare Adjamé');
insert into public.bus_staff (company_id, profile_id, role) values (th.u(2)::uuid, th.u(8)::uuid, 'gare');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) select th.u(n)::uuid, th.u(2)::uuid, 'DOM' || n, 'Grand', 50, true from generate_series(1, 4) n;
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa)
select th.u(n)::uuid, th.u(2)::uuid, th.u(n)::uuid, o, d, now() + make_interval(hours => h), now() + make_interval(hours => h + 6), 6000 from (values (1,'Abidjan','Bouaké',72),(2,'Abidjan','Bouaké',96),(3,'Bouaké','Abidjan',72),(4,'Abidjan','Bouaké',120)) x(n, o, d, h);
create function th.send(p_k text, p_dep int, p_w numeric, p_size text, p_pick jsonb, p_deliv jsonb) returns void language sql as $$
  select th.keep(p_k, public.colis_send(th.u(p_dep)::uuid, 'Koffi Destin', '0708091011', p_w, p_size::colis_size, 'standard', 'standard', 20000, true, p_pick, p_deliv)) $$;
grant execute on all functions in schema th to authenticated;

-- ===== Rôles, coursiers et relais =====
select th.check_true((select count(*) = 9 from public.role_catalog), 'deux nouveaux rôles au catalogue');
set role authenticated; select th.as_user(th.u(7));
select th.expect_error($q$select public.colis_courier_save('Abidjan', 'Cocody', 'moto', 'AB123')$q$, 'Rôle Coursier', 'sans rôle : pas coursier');
select th.expect_error($q$select public.colis_relay_save('Faux', 'Abidjan', 'Cocody', 'Rue 12 porte 3', '8 h - 20 h', '0707070707')$q$, 'Rôle Point relais', 'sans rôle : pas de relais');
select th.as_user(th.u(3)); select th.expect_error($q$select public.colis_courier_save('Abidjan', 'Lune', 'moto', 'AB123')$q$, 'quartier', 'quartier inconnu à Abidjan');
select th.expect_error($q$select public.colis_courier_online(true)$q$, 'Enregistrez', 'en ligne sans fiche');
select public.colis_courier_save('Abidjan', 'Cocody', 'moto', 'ab123'); select public.colis_courier_online(true);
select th.as_user(th.u(4)); select public.colis_courier_save('Bouaké', 'Commerce', 'camionnette', 'cd456'); select public.colis_courier_online(true);
select th.as_user(th.u(5)); select public.colis_relay_save('Boutique Cocody', 'Abidjan', 'Cocody', 'Rue des Jardins 5', '8 h - 20 h', '07 07 07 07 05');
select th.as_user(th.u(6)); select public.colis_relay_save('Station Bouaké', 'Bouaké', 'Commerce', 'Avenue du Marché', '7 h - 22 h', '0707070706');
select th.expect(9, 'relais:', 'Point relais à valider%Station Bouaké%', 'équipe prévenue du relais'); 
select th.as_user(th.u(1)); select th.check_true((select count(*) from public.colis_relay_list('Bouaké')) = 0, 'relais non validé : invisible');
select th.expect_error(format($q$select public.colis_relay_decide((select id from public.colis_relay_list('Bouaké')), true, null)$q$), 'Réservé', 'seule l''équipe valide');
reset role; select th.keep('rA', (select id from public.colis_relays where city = 'Abidjan')), th.keep('rB', (select id from public.colis_relays where city = 'Bouaké')); set role authenticated;
select th.as_user(th.u(9)); select th.expect_error($q$select public.colis_relay_decide(th.id('rA'), false, '')$q$, 'Motif', 'refus sans motif'); select public.colis_relay_decide(th.id('rA'), true, null); select public.colis_relay_decide(th.id('rB'), true, null);
select th.expect(6, 'relais:', 'Votre point relais est ouvert%', 'relais prévenu');

-- ===== Envoi : prix et contrôles =====
select th.as_user(th.u(1));
select th.check_true((select domicile = 1000 and relais = 700 from public.colis_fees('petit')), 'prix de la collecte et du relais');
select th.expect_error($q$select th.send('x', 1, 4, 'petit', th.dom('Lune', 48), null)$q$, 'quartier', 'collecte : quartier inconnu');
select th.expect_error($q$select th.send('x', 1, 4, 'petit', th.dom('Cocody', 48) - 'address', null)$q$, 'adresse', 'collecte : adresse obligatoire');
select th.expect_error($q$select th.send('x', 1, 4, 'petit', th.dom('Cocody', 48) - 'date', null)$q$, 'créneau', 'collecte : créneau obligatoire');
select th.expect_error($q$select th.send('x', 1, 4, 'petit', th.dom('Cocody', 96), null)$q$, '2 h avant', 'collecte après le départ refusée');
select th.expect_error($q$select th.send('x', 1, 4, 'petit', th.dom('Cocody', -48), null)$q$, 'déjà commencé', 'collecte dans le passé refusée');
select th.expect_error($q$select th.send('x', 1, 4, 'petit', null, th.dom('Commerce', 24))$q$, '7 jours', 'livraison avant l''arrivée refusée');
select th.expect_error($q$select th.send('x', 1, 4, 'petit', null, jsonb_build_object('mode', 'relais', 'relay', th.id('rA')))$q$, 'n''est pas à Bouaké', 'relais de la mauvaise ville');
select th.expect_error($q$select th.send('x', 1, 4, 'petit', '{"mode": "drone"}', null)$q$, 'inconnu', 'mode inconnu');
select set_config('th.b0', th.bal(1)::text, false);
select th.send('a', 1, 4, 'petit', th.dom('Cocody', 48), th.dom('Commerce', 120));
select th.check_true((select total_fcfa = transport_fcfa + insurance_fcfa + 2000 and pickup_mode = 'domicile' and delivery_mode = 'domicile' from th.p('a')) and th.bal(1) = current_setting('th.b0')::bigint - (th.p('a')).total_fcfa, 'domicile à domicile : 2 000 FCFA en plus, Wallet exact');
select th.expect(3, 'mission:', 'Colis à collecter | Cocody, Abidjan%', 'coursier en ligne prévenu'); select th.check_true(th.last(4, 'mission:') is null, 'pas le coursier d''une autre ville');
select th.expect_error($q$select sender_code from public.colis_parcels$q$, 'permission denied', 'code de collecte illisible directement');
select th.expect_error($q$select * from public.colis_legs$q$, 'permission denied', 'adresses illisibles directement');

-- ===== Modifier, renoncer =====
select public.colis_change_leg(th.legid('a', 'collecte'), th.dom('Riviera', 48, 12)); select th.check_true((th.leg('a', 'collecte')).zone = 'Riviera', 'collecte modifiée');
select th.as_user(th.u(7)); select th.expect_error($q$select public.colis_change_leg(th.legid('a', 'collecte'), th.dom('Cocody', 48))$q$, 'introuvable', 'un tiers ne modifie pas');
select th.expect_error($q$select public.colis_to_station(th.legid('a', 'collecte'))$q$, 'introuvable', 'un tiers ne renonce pas');
select th.as_user(th.u(1)); select th.send('b', 1, 4, 'petit', th.dom('Cocody', 48), null);
select th.check_true(public.colis_to_station(th.legid('b', 'collecte')) = 1000 and (select pickup_mode = 'gare' and refunded_fcfa = 1000 and status = 'enregistre' from th.p('b')), 'renoncer à la collecte : 1 000 FCFA rendus');
select public.colis_cancel(th.id('b')); select th.check_true((select refunded_fcfa = total_fcfa from th.p('b')), 'puis annulation : le reste est rendu, pas plus');

-- ===== Collecte =====
select th.as_user(th.u(7)); select th.expect_error($q$select public.colis_take(th.legid('a', 'collecte'))$q$, 'Rôle Coursier', 'mission : rôle obligatoire');
select th.as_user(th.u(4)); select th.expect_error($q$select public.colis_take(th.legid('a', 'collecte'))$q$, 'votre ville', 'mission d''une autre ville');
select th.as_user(th.u(3));
select th.check_true((select net_fcfa = 880 and zone = 'Riviera' and mode = 'domicile' from public.colis_missions()), 'mission visible, gain net 880 FCFA');
select public.colis_take(th.legid('a', 'collecte')); select th.expect(1, 'coursier:', 'Un coursier viendra%', 'expéditrice prévenue');
select th.check_true((select address = 'Rue des Jardins 12' and contact_phone like '%4444441' and station = 'Gare Adjamé' from public.colis_my_missions()), 'adresse et téléphone après acceptation');
select public.colis_untake(th.legid('a', 'collecte')); select th.check_true((select count(*) from public.colis_missions()) = 1, 'renoncement : mission reproposée'); select public.colis_take(th.legid('a', 'collecte'));
select th.as_user(th.u(1)); select th.expect_error($q$select public.colis_change_leg(th.legid('a', 'collecte'), th.dom('Cocody', 48))$q$, 'déjà', 'plus de modification après acceptation');
select set_config('th.sc', public.colis_my_pickup_code(th.id('a')), false); select set_config('th.otp', public.colis_my_otp(th.id('a')), false);
select th.check_true((select courier_name = 'Moussa' and courier_phone is not null from public.colis_parcel_legs(th.id('a')) where kind = 'collecte'), 'expéditrice : prénom et téléphone du coursier');
select th.as_user(th.u(3)); select th.check_true(public.colis_my_pickup_code(th.id('a')) is null and public.colis_my_otp(th.id('a')) is null, 'le coursier ne lit aucun code');
select th.expect_error($q$select public.colis_pick(th.legid('a', 'collecte'), 'zzzz', 4)$q$, 'incorrect', 'mauvais code de collecte');
select th.expect_error($q$select public.colis_pick(th.legid('a', 'collecte'), current_setting('th.sc'), 8)$q$, 'Écart de poids', 'colis trop lourd refusé');
select public.colis_pick(th.legid('a', 'collecte'), current_setting('th.sc'), 4.2); select th.check_true((select place = 'coursier' and holder_id = th.u(3)::uuid from th.p('a')), 'colis chez le coursier');
select th.expect_error($q$select public.colis_untake(th.legid('a', 'collecte'))$q$, 'déjà récupéré', 'pas de renoncement avec le colis en main');
select th.as_user(th.u(1)); select th.expect_error($q$select public.colis_cancel(th.id('a'))$q$, 'déjà pris en charge', 'pas d''annulation quand le coursier a le colis');
select th.as_user(th.u(8)); select th.check_true((select leg_status = 'recupere' and courier = 'Moussa' and place = 'coursier' from public.colis_manifest(th.u(1)::uuid) where ref = (th.p('a')).ref), 'gare : colis attendu avec le coursier');
select public.colis_receive(th.u(1)::uuid, (th.p('a')).ref, 4.2);
select th.check_true((select status = 'terminee' and courier_net_fcfa = 880 and commission_fcfa = 120 from th.leg('a', 'collecte')) and th.bal(3) = 880 and (th.p('a')).place = 'gare_depart', 'gare : reçu, coursier payé 880 FCFA');

-- ===== Annulation tardive, capacité, propre colis =====
select th.as_user(th.u(1)); select th.send('c', 1, 14, 'moyen', th.dom('Cocody', 48), null); select th.send('c2', 1, 14, 'moyen', th.dom('Cocody', 48), null);
select th.as_user(th.u(3)); select public.colis_take(th.legid('c', 'collecte'));
select th.expect_error($q$select public.colis_take(th.legid('c2', 'collecte'))$q$, 'Capacité', 'moto : 25 kg maximum'); select th.check_true((select count(*) from public.colis_missions()) = 0, 'mission trop lourde non proposée');
select th.as_user(th.u(1)); select set_config('th.b1', th.bal(1)::text, false); select public.colis_cancel(th.id('c'));
select th.check_true((select refunded_fcfa = total_fcfa - 750 and status = 'annule' from th.p('c')) and th.bal(1) = current_setting('th.b1')::bigint + (th.p('c')).total_fcfa - 750 and th.bal(3) = 880 + 660, 'annulation tardive : 750 gardés, 660 au coursier');
select public.colis_cancel(th.id('c2'));

-- ===== Relais de départ et d'arrivée =====
select th.send('r', 1, 3, 'petit', jsonb_build_object('mode', 'relais', 'relay', th.id('rA')), jsonb_build_object('mode', 'relais', 'relay', th.id('rB')));
select th.check_true((select total_fcfa = transport_fcfa + insurance_fcfa + 1400 from th.p('r')), 'relais à relais : 1 400 FCFA'); select th.expect(5, 'relais:', 'Un colis va être déposé%', 'relais de départ prévenu');
select th.as_user(th.u(3)); select th.check_true((select count(*) from public.colis_missions()) = 0, 'pas de mission avant le dépôt au relais');
select th.as_user(th.u(6)); select th.expect_error($q$select public.colis_relay_receive((th.p('r')).ref, 3)$q$, 'pas encore', 'relais d''arrivée : trop tôt') where (th.leg('r', 'livraison')).status <> 'attente';
select th.expect_error($q$select public.colis_relay_receive((th.p('r')).ref, 3)$q$, 'pas encore', 'relais d''arrivée : le coursier n''a pas le colis');
select th.as_user(th.u(5)); select th.check_true(public.colis_relay_receive((th.p('r')).ref, 3) = 'depart' and (th.p('r')).place = 'relais_depart', 'relais : colis reçu');
select th.check_true((select here and who = 'Awa' from public.colis_relay_parcels()), 'relais : liste des colis');
select th.expect_error($q$select public.colis_hand_over(th.legid('r', 'collecte'))$q$, 'Aucun coursier', 'relais : pas de remise sans coursier');
select th.as_user(th.u(8)); select th.expect_error($q$select public.colis_receive(th.u(1)::uuid, (th.p('r')).ref, 3)$q$, 'point relais', 'gare : colis encore au relais');
select th.as_user(th.u(3)); select public.colis_take(th.legid('r', 'collecte')); select th.expect_error($q$select public.colis_hand_over(th.legid('r', 'collecte'))$q$, 'introuvable', 'le coursier ne se sert pas lui-même');
select th.as_user(th.u(5)); select public.colis_hand_over(th.legid('r', 'collecte')); select th.check_true(th.bal(5) = 200, 'relais payé 200 FCFA');
select th.as_user(th.u(8)); select public.colis_receive(th.u(1)::uuid, (th.p('r')).ref, 3); select th.check_true((th.leg('r', 'collecte')).courier_net_fcfa = 416 and th.bal(3) = 880 + 660 + 416, 'coursier payé 416 FCFA (700 − 84 − 200)');

-- ===== L'expéditrice vient elle-même malgré la collecte ; un colis resté chez le coursier au départ =====
select th.as_user(th.u(1)); select th.send('m', 1, 2, 'petit', th.dom('Cocody', 48), th.dom('Commerce', 120)); select th.send('n', 1, 2, 'petit', th.dom('Cocody', 48), null); select set_config('th.scn', public.colis_my_pickup_code(th.id('n')), false); select set_config('th.otpn', public.colis_my_otp(th.id('n')), false);
select th.as_user(th.u(8)); select public.colis_receive(th.u(1)::uuid, (th.p('m')).ref, 2); select th.check_true((select status = 'annulee' and refunded_fcfa = 1000 from th.leg('m', 'collecte')) and (th.p('m')).refunded_fcfa = 1000, 'venue elle-même : collecte remboursée');
select th.as_user(th.u(3)); select public.colis_take(th.legid('n', 'collecte')); select public.colis_pick(th.legid('n', 'collecte'), current_setting('th.scn'), 2);
reset role; update public.bus_departures set status = 'en_route' where id = th.u(1)::uuid; set role authenticated;
select th.check_true((select status = 'annule' and refunded_fcfa = total_fcfa and place = 'coursier' from th.p('n')), 'coursier en retard : expéditrice remboursée'); select th.check_true(th.bal(3) = 880 + 660 + 416, 'coursier en retard : pas payé');
select th.expect(3, 'mission:', 'Mission annulée%rendez le colis%', 'coursier : doit rendre le colis');
select th.as_user(th.u(1)); select th.check_true(public.colis_my_otp(th.id('n')) = current_setting('th.otpn'), 'le code reste lisible pour récupérer le colis');
select th.as_user(th.u(3)); select th.check_true((select to_return from public.colis_my_missions()), 'colis à rendre affiché'); select th.expect_error($q$select public.colis_give_back((th.p('n')).ref, '000')$q$, 'incorrect', 'retour : code obligatoire');
select public.colis_give_back((th.p('n')).ref, current_setting('th.otpn')); select th.check_true((select place = 'expediteur' from th.p('n')) and (select count(*) from public.colis_my_missions()) = 0, 'colis rendu');
select th.check_true((select status = 'en_transit' and place = 'autocar' from th.p('a')), 'colis en gare : parti avec l''autocar');

-- ===== Arrivée : contrôle, manquant, livraison =====
reset role; update public.bus_departures set status = 'termine', departs_at = now() - interval '6 hours', arrives_at = now() where id = th.u(1)::uuid; set role authenticated;
select th.expect(4, 'mission:', 'Colis à livrer | Commerce, Bouaké%', 'coursier de Bouaké prévenu'); select th.expect(1, 'colis:', '%livraison à venir%', 'texte d''arrivée adapté');
select th.as_user(th.u(8)); select public.colis_check_arrival(th.u(1)::uuid, (th.p('a')).ref, 'bon', 'A3'); select public.colis_check_arrival(th.u(1)::uuid, (th.p('m')).ref, 'manquant', null);
select th.expect(9, 'colis-etat:', 'Colis manquant%', 'équipe prévenue du manquant'); select th.check_true((select shelf = 'A3' from th.p('a')), 'rangement noté');
select th.as_user(th.u(7)); select th.expect_error($q$select public.colis_check_arrival(th.u(1)::uuid, (th.p('a')).ref, 'bon', 'A3')$q$, 'Réservé', 'contrôle réservé à la gare');
select th.as_user(th.u(4)); select public.colis_take(th.legid('a', 'livraison')); select public.colis_take(th.legid('m', 'livraison')); select public.colis_take(th.legid('r', 'livraison'));
select th.expect_error($q$select public.colis_leg_deliver(th.legid('a', 'livraison'), current_setting('th.otp'))$q$, 'pas à cette étape', 'pas de livraison sans avoir le colis');
select th.as_user(th.u(8)); select th.expect_error($q$select public.colis_hand_over(th.legid('m', 'livraison'))$q$, 'pas en gare', 'colis manquant : pas de remise au coursier');
select public.colis_check_arrival(th.u(1)::uuid, (th.p('m')).ref, 'bon', 'A4');
select public.colis_hand_over(th.legid('a', 'livraison')); select public.colis_hand_over(th.legid('m', 'livraison')); select public.colis_hand_over(th.legid('r', 'livraison'));
select th.expect_error($q$select public.colis_deliver(th.u(1)::uuid, (th.p('a')).ref, current_setting('th.otp'))$q$, 'plus en gare', 'gare : ne remet pas un colis parti');
select th.as_user(th.u(4)); select th.expect_error($q$select public.colis_leg_deliver(th.legid('a', 'livraison'), '1')$q$, 'incorrect', 'livraison : code du destinataire');
select set_config('th.b2', th.bal(2)::text, false); select th.check_true(public.colis_leg_deliver(th.legid('a', 'livraison'), current_setting('th.otp')) = 880, 'livré : coursier payé');
select th.check_true((select status = 'livre' and place = 'destinataire' and company_net_fcfa = transport_fcfa - round(transport_fcfa * 0.12) from th.p('a')) and th.bal(2) = current_setting('th.b2')::bigint + (th.p('a')).company_net_fcfa, 'compagnie payée à la livraison');
-- relais d'arrivée
select th.as_user(th.u(6)); select th.check_true(public.colis_relay_receive((th.p('r')).ref, null) = 'arrivee', 'relais d''arrivée : reçu'); select th.expect(1, 'coursier:', 'Colis au point relais%', 'expéditrice prévenue');
select th.as_user(th.u(1)); select set_config('th.otpr', public.colis_my_otp(th.id('r')), false); select th.as_user(th.u(5)); select th.expect_error($q$select public.colis_relay_deliver((th.p('r')).ref, current_setting('th.otpr'))$q$, 'pas chez vous', 'un autre relais ne remet pas');
select th.as_user(th.u(6)); select th.expect_error($q$select public.colis_relay_deliver((th.p('r')).ref, 'x')$q$, 'incorrect', 'relais : code obligatoire'); select public.colis_relay_deliver((th.p('r')).ref, current_setting('th.otpr'));
select th.check_true(th.bal(6) = 200 and (th.p('r')).status = 'livre', 'relais payé, colis remis');
-- échecs et retour en gare
select th.as_user(th.u(4)); select th.expect_error($q$select public.colis_leg_fail(th.legid('m', 'livraison'), 'pluie')$q$, 'motif', 'échec : motif obligatoire');
select th.check_true(not public.colis_leg_fail(th.legid('m', 'livraison'), 'absent'), 'premier échec : second passage'); select th.expect(1, 'coursier:', 'Livraison impossible : destinataire absent%repassera%', 'expéditrice prévenue de l''échec');
select th.expect_error($q$select public.colis_leg_fail(th.legid('m', 'livraison'), 'absent')$q$, '2 h', 'deux passages à la suite refusés'); reset role; update public.colis_legs set updated_at = now() - interval '3 hours' where status = 'recupere'; set role authenticated;
select th.as_user(th.u(8)); select th.expect_error($q$select public.colis_take_back(th.legid('m', 'livraison'), 'B1')$q$, 'pas en retour', 'pas de retour avant deux passages');
select th.as_user(th.u(4)); select th.check_true(public.colis_leg_fail(th.legid('m', 'livraison'), 'injoignable'), 'second échec : retour en gare');
select th.as_user(th.u(8)); select public.colis_take_back(th.legid('m', 'livraison'), 'B1'); select th.check_true((select status = 'echouee' and courier_net_fcfa = 880 from th.leg('m', 'livraison')) and (select place = 'gare_arrivee' and shelf = 'B1' and delivery_mode = 'gare' and status = 'arrive' from th.p('m')), 'retour en gare : coursier payé');
select th.as_user(th.u(1)); select set_config('th.otpm', public.colis_my_otp(th.id('m')), false); select th.as_user(th.u(8)); select public.colis_deliver(th.u(1)::uuid, (th.p('m')).ref, current_setting('th.otpm')); select th.check_true((th.p('m')).status = 'livre', 'retrait en gare après échec');

-- ===== Le destinataire vient en gare avant le coursier ; départ annulé par la compagnie =====
select th.as_user(th.u(1)); select th.send('g', 2, 2, 'petit', null, th.dom('Commerce', 144)); select th.send('h', 4, 2, 'petit', th.dom('Cocody', 72), null); select set_config('th.otpg', public.colis_my_otp(th.id('g')), false); select set_config('th.sch', public.colis_my_pickup_code(th.id('h')), false); select set_config('th.otph', public.colis_my_otp(th.id('h')), false);
select th.as_user(th.u(8)); select public.colis_receive(th.u(2)::uuid, (th.p('g')).ref, 2); reset role; update public.bus_departures set status = 'en_route' where id = th.u(2)::uuid; update public.bus_departures set status = 'termine' where id = th.u(2)::uuid; set role authenticated;
select th.as_user(th.u(8)); select public.colis_deliver(th.u(2)::uuid, (th.p('g')).ref, current_setting('th.otpg')); select th.check_true((select refunded_fcfa = 1000 and status = 'livre' from th.p('g')), 'retrait en gare : livraison remboursée');
select th.as_user(th.u(3)); select public.colis_take(th.legid('h', 'collecte')); select public.colis_pick(th.legid('h', 'collecte'), current_setting('th.sch'), 2); select th.as_user(th.u(8)); select public.colis_receive(th.u(4)::uuid, (th.p('h')).ref, 2);
reset role; update public.bus_departures set status = 'annule' where id = th.u(4)::uuid; set role authenticated;
select th.check_true((select status = 'annule' and refunded_fcfa = total_fcfa and place = 'gare_depart' from th.p('h')), 'départ annulé : tout est remboursé'); select th.as_user(th.u(8)); select th.check_true((select count(*) from public.colis_manifest(th.u(4)::uuid)) = 1, 'gare : colis à rendre encore listé');
select public.colis_give_back((th.p('h')).ref, current_setting('th.otph')); select th.check_true((select count(*) from public.colis_manifest(th.u(4)::uuid)) = 0, 'gare : colis rendu');

-- ===== Papiers, blocage, statistiques, photos =====
reset role; insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review) values (th.u(3)::uuid, 'role', 'coursier', 'Assurance', th.u(3) || '/x16.pdf', 'application/pdf', 10, current_date - 1, 'initial'); set role authenticated;
select th.as_user(th.u(1)); select th.send('q', 3, 2, 'petit', null, null); select th.as_user(th.u(3)); select th.expect_error($q$select public.colis_courier_online(true)$q$, 'Assurance', 'assurance expirée : coursier bloqué');
reset role; update public.documents set expires_on = current_date + 90, review = 'a_verifier' where owner_id = th.u(3)::uuid; set role authenticated; select th.as_user(th.u(3)); select public.colis_courier_online(true); select th.check_true(true, 'pièce renouvelée en vérification : le coursier continue');
select th.check_true((select missions = 3 and net_fcfa = 880 + 660 + 416 + 880 from public.colis_courier_stats() where period = 'Total'), 'gains du coursier exacts');
select th.as_user(th.u(1)); select th.photo(th.id('q') || '/' || gen_random_uuid() || '.jpg'); select public.colis_photo_add(th.id('q'), (select name from storage.objects where bucket_id = 'colis')); select th.check_true((select count(*) from public.colis_photo_list(th.id('q'))) = 1, 'photo ajoutée par l''expéditrice');
select th.as_user(th.u(7)); select th.expect_error($q$select th.photo(th.id('q') || '/' || gen_random_uuid() || '.jpg')$q$, 'row-level security', 'un tiers n''envoie pas de photo'); select th.check_true((select count(*) from storage.objects where bucket_id = 'colis') = 0 and (select count(*) from public.colis_photo_list(th.id('q'))) = 0, 'un tiers ne voit pas les photos');
select th.as_user(th.u(8)); select th.check_true((select count(*) from storage.objects where bucket_id = 'colis') = 1, 'la gare voit la photo');
select th.as_user(null); reset role; set role anon; select th.check_true((select count(*) > 5 from public.colis_track((th.p('a')).ref)), 'suivi public : toutes les étapes'); select th.check_true((select bool_and(event_note not like '%Jardins%' and event_note not like '%0708%') from public.colis_track((th.p('a')).ref)), 'suivi public : ni adresse ni téléphone');
reset role;
-- l'argent : payé = rendu + compagnie + commissions + assurance + coursiers + relais (hors trajets déjà faits puis départ annulé)
select th.check_true((select bool_and(c.total_fcfa = c.refunded_fcfa + c.company_net_fcfa + c.commission_fcfa + c.insurance_fcfa + coalesce((select sum(l.courier_net_fcfa + l.relay_net_fcfa + l.commission_fcfa) from public.colis_legs l where l.parcel_id = c.id), 0))
  from public.colis_parcels c where c.sender_id = th.u(1)::uuid and c.status = 'livre'), 'colis livrés : aucun FCFA perdu ni créé');
select th.check_true((select total_fcfa = refunded_fcfa + 750 from th.p('c')) and (select courier_net_fcfa + commission_fcfa = 750 from th.leg('c', 'collecte')), 'annulation tardive : compte juste');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 16 PASSENT ==='; end $$;
