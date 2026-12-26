-- Tests réels du Lot 14 (Billets et compagnie).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000141' || n::text $$;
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

insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'bil' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507222222' || n)
from (values (1,'Awa Voyageuse'),(2,'Patron Un'),(3,'Patron Deux'),(4,'Tiers Curieux'),(5,'Chauffeur Un'),(6,'Agent Gare'),(7,'Gestionnaire Un'),(9,'Admin Quatorze')) x(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
insert into public.profile_roles (profile_id, role, status) select th.u(n)::uuid, 'compagnie', 'actif' from unnest(array[2,3]) n;
select public.wallet_post(th.u(1)::uuid, 200000, 'recharge_simulee', 'essai', null);
insert into public.bus_companies (id, owner_id, name) values (th.u(2)::uuid, th.u(2)::uuid, 'Cie Un'), (th.u(3)::uuid, th.u(3)::uuid, 'Cie Deux');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.u(1)::uuid, th.u(2)::uuid, 'BIL1', 'Grand', 50, true), (th.u(2)::uuid, th.u(2)::uuid, 'BIL2', 'Petit', 8, true), (th.u(3)::uuid, th.u(3)::uuid, 'BIL3', 'Autre', 50, true), (th.u(4)::uuid, th.u(2)::uuid, 'BIL4', 'Nonvalide', 50, false);
insert into public.bus_drivers values (th.u(2)::uuid, th.u(5)::uuid);
create function th.dep(n int, co int, ve int, h numeric, price int) returns void language sql as $$
  insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa)
  values (th.u(n)::uuid, th.u(co)::uuid, th.u(ve)::uuid, 'Abidjan', 'Bouaké', now() + make_interval(mins => (h * 60)::int), now() + make_interval(mins => (h * 60)::int + 300), price) $$;
select th.dep(1, 2, 1, 72, 6000), th.dep(2, 3, 3, 96, 8000), th.dep(3, 2, 1, 12, 6000), th.dep(4, 3, 3, 48, 4000);

-- ===== Un voyageur ordinaire voit le départ (défaut corrigé) =====
set role authenticated; select th.as_user(th.u(1));
select th.check_true((select count(*) from public.bus_vehicles) = 0 and (select seats = 50 and vehicle = 'Grand' and company = 'Cie Un' and on_sale from public.bus_departure_info(th.u(1)::uuid)), 'voyageur : nombre de sièges et compagnie lisibles');
select th.keep('b', public.bus_book(th.u(1)::uuid, '[{"seat":2,"name":"Awa"},{"seat":3,"name":"Junior"}]', 1));       -- 12 000 + 2 000
select th.check_true((select total_fcfa = 14000 and refund_now = 14000 and change_fee = 0 and company = 'Cie Un' from public.bus_my_bookings() where id = th.id('b')), 'mes billets : compagnie, remboursement et frais connus d''avance');
select th.check_true((select count(*) = 2 and count(distinct code) = 2 and min(length(code)) = 16 from public.bus_tickets(th.id('b'))), 'un code par voyageur');
select set_config('th.c1', (select code from public.bus_tickets(th.id('b')) where seat_no = 2), false);
select th.expect_error($q$select code from public.bus_booking_seats$q$, 'permission denied', 'code illisible directement');
select th.as_user(th.u(2)); select th.check_true((select count(*) from public.bus_tickets(th.id('b'))) = 0, 'la compagnie ne lit pas les codes');

-- ===== Modification =====
select th.as_user(th.u(1));
select th.check_true((select fee = 0 and diff = 500 from public.bus_change_quote(th.id('b'), th.u(1)::uuid, array[1,3])), 'même départ : seul le supplément fenêtre change');
select th.expect_error(format($q$select public.bus_change(%L, th.u(1)::uuid, array[1,3], 0)$q$, th.id('b')), 'montant a changé', 'montant confirmé par le voyageur');
select th.expect_error(format($q$select public.bus_change(%L, th.u(1)::uuid, array[3,2], 0)$q$, th.id('b')), 'Rien', 'aucun changement');
select th.expect_error(format($q$select public.bus_change(%L, th.u(1)::uuid, array[1], 0)$q$, th.id('b')), '2 siège', 'même nombre de sièges');
select th.expect_error(format($q$select public.bus_change(%L, th.u(1)::uuid, array[1,51], 0)$q$, th.id('b')), 'invalide', 'siège inexistant');
select public.bus_change(th.id('b'), th.u(1)::uuid, array[3,1], 500);
select th.check_true((select string_agg(seat_no || passenger_name, ',' order by seat_no) = '1Awa,3Junior' from public.bus_tickets(th.id('b'))) and th.bal(1) = 185500, 'siège changé, noms gardés, 500 FCFA payés');
select th.check_true((select bool_and(code <> current_setting('th.c1')) from public.bus_tickets(th.id('b'))), 'l''ancien QR ne marche plus');
select public.bus_change(th.id('b'), th.u(2)::uuid, array[1,3], 4000); reset role;
select th.check_true(th.bal(1) = 181500 and (select total_fcfa = 18500 and departure_id = th.u(2)::uuid from public.bus_bookings where id = th.id('b')) and public.bus_seats_left(th.u(1)::uuid) = 50 and public.bus_seats_left(th.u(2)::uuid) = 48, 'autre compagnie : différence payée, sièges libérés et repris');
select th.expect(3, 'autocar:', 'Billet déplacé%', 'nouvelle compagnie prévenue'); select th.expect(2, 'autocar-parti:', 'Un voyageur a changé%', 'ancienne compagnie prévenue');
set role authenticated; select th.as_user(th.u(1)); select public.bus_change(th.id('b'), th.u(4)::uuid, array[1,3], -8000);
select th.check_true(th.bal(1) = 189500, 'plus de 24 h : la baisse de prix est rendue');
select th.as_user(th.u(4)); select th.expect_error(format($q$select public.bus_change(%L, th.u(1)::uuid, array[1,3], 0)$q$, th.id('b')), 'introuvable', 'pas le billet d''un autre');
-- moins de 24 h
select th.as_user(th.u(1)); select th.keep('t', public.bus_book(th.u(3)::uuid, '[{"seat":2,"name":"Awa"}]', 0));
select th.check_true((select refund_now = 3000 and change_fee = 1000 from public.bus_my_bookings() where id = th.id('t')), 'entre 6 et 24 h : 50 % ou 1 000 FCFA de frais');
select public.bus_change(th.id('t'), th.u(4)::uuid, array[6], 1000);
select th.check_true((select total_fcfa = 7000 and fees_fcfa = 1000 and refund_now = 3000 from public.bus_my_bookings() where id = th.id('t')) and th.bal(1) = 182500, 'baisse non rendue, et pas de contournement : remboursement limité à 50 % hors frais');
select th.check_true(public.bus_cancel_booking(th.id('t')) = 3000 and th.bal(1) = 185500, 'annulation après modification tardive'); reset role;
select th.check_true(th.bal(3) = 3680, 'la compagnie reçoit le reste net de 8 %');
update public.bus_departures set departs_at = now() + interval '3 hours' where id = th.u(3)::uuid; set role authenticated; select th.as_user(th.u(1));
select th.keep('u', public.bus_book(th.u(3)::uuid, '[{"seat":2,"name":"Awa"}]', 0));
select th.expect_error(format($q$select public.bus_change(%L, th.u(1)::uuid, array[2], 0)$q$, th.id('u')), '6 h avant', 'moins de 6 h : modification fermée');

-- ===== Équipe =====
select th.as_user(th.u(7)); select th.expect_error($q$select public.bus_team_add('bil7@test.ci', 'gestionnaire')$q$, 'propriétaire', 'personne ne s''ajoute soi-même');
select th.as_user(th.u(2)); select public.bus_team_add('BIL7@test.ci', 'gestionnaire'); select public.bus_team_add('bil6@test.ci', 'gare');
select th.expect_error($q$select public.bus_team_add('bil3@test.ci', 'gare')$q$, 'autre compagnie', 'pas le patron d''une autre compagnie');
select th.expect_error($q$select public.bus_team_add('bil6@test.ci', 'patron')$q$, 'rôle', 'rôle inconnu');
select th.check_true((select count(*) from public.bus_company_people()) = 3 and (select my_role from public.bus_my_space()) = 'proprietaire', 'équipe visible avec les noms');
select th.as_user(th.u(7)); select th.check_true(public.bus_my_company() = th.u(2)::uuid and (select count(*) from public.bus_company_departures()) = 2, 'gestionnaire : voit et gère les départs');
select public.bus_set_sales(th.u(1)::uuid, false);
select th.expect_error($q$select public.bus_company_profile('Volée', null, null)$q$, 'propriétaire', 'gestionnaire : ne change pas le profil');
select th.as_user(th.u(6)); select th.expect_error($q$select public.bus_set_sales(th.u(1)::uuid, true)$q$, 'introuvable', 'agent de gare : ne gère pas les départs');
select th.check_true((select count(*) from public.bus_manifest(th.u(3)::uuid)) = 1 and (select count(*) from public.bus_company_departures()) = 2 and (select count(*) from public.bus_company_people()) = 0 and (select count(*) from public.bus_company_stats()) = 0, 'agent de gare : listes de voyageurs, pas les comptes ni l''équipe');

-- ===== Vente suspendue =====
select th.as_user(th.u(1)); select th.check_true((select count(*) from public.bus_search('Abidjan', 'Bouaké') where id = th.u(1)::uuid) = 0, 'vente suspendue : absent de la recherche');
select th.expect_error($q$select public.bus_book(th.u(1)::uuid, '[{"seat":9,"name":"X"}]', 0)$q$, 'suspendue', 'vente suspendue : pas de réservation');
select th.expect_error(format($q$select public.bus_change(%L, th.u(1)::uuid, array[1,3], 0)$q$, th.id('b')), 'plus disponible', 'ni de billet déplacé dessus');
select th.as_user(th.u(2)); select public.bus_set_sales(th.u(1)::uuid, true);

-- ===== Contrôle par QR =====
select th.as_user(th.u(1)); select public.bus_cancel_booking(th.id('u'));
select th.keep('g', public.bus_book(th.u(3)::uuid, '[{"seat":5,"name":"Awa"},{"seat":6,"name":"Junior"}]', 0));
select set_config('th.g1', (select code from public.bus_tickets(th.id('g')) where seat_no = 5), false), set_config('th.g2', (select code from public.bus_tickets(th.id('g')) where seat_no = 6), false);
select th.check_true((select count(*) from public.bus_check(current_setting('th.g1'))) = 0, 'le voyageur ne peut pas contrôler');
select th.as_user(th.u(6)); select th.check_true((select verdict = 'trop_tot' and passenger_name = 'Awa' from public.bus_check(lower(current_setting('th.g1')))), 'contrôle : trop tôt');
select th.expect_error($q$select public.bus_board_code(current_setting('th.g1'))$q$, '2 h avant', 'embarquement fermé avant 2 h');
reset role; update public.bus_departures set departs_at = now() + interval '1 hour', driver_id = th.u(5)::uuid where id = th.u(3)::uuid; set role authenticated;
select th.as_user(th.u(3)); select th.expect_error($q$select public.bus_board_code(current_setting('th.g1'))$q$, 'ne contrôlez pas', 'une autre compagnie ne peut pas embarquer');
select th.as_user(th.u(5)); select th.check_true(public.bus_board_code(current_setting('th.g1')) = 'Siège 5 : Awa embarqué', 'le chauffeur embarque un voyageur');
select th.expect_error($q$select public.bus_board_code(current_setting('th.g1'))$q$, 'déjà embarqué', 'le même QR une seule fois');
select th.check_true((select count(boarded_at) = 1 and count(*) = 2 from public.bus_manifest(th.u(3)::uuid)) and (select verdict = 'deja' from public.bus_check(current_setting('th.g1'))), 'groupe : chacun son embarquement');
reset role; select set_config('th.ref', (select ref from public.bus_bookings where id = th.id('g')), false); set role authenticated;
select th.as_user(th.u(6)); select public.bus_board(th.u(3)::uuid, current_setting('th.ref'));
select th.check_true((select count(boarded_at) = 2 from public.bus_manifest(th.u(3)::uuid)), 'par référence : le reste du groupe');
select th.as_user(th.u(1)); select th.expect_error(format($q$select public.bus_cancel_booking(%L)$q$, th.id('g')), 'plus être annulé', 'embarqué : plus d''annulation');
select th.expect_error(format($q$select public.bus_board_seats(%L, null)$q$, th.id('g')), 'permission denied', 'fonction interne fermée');

-- ===== Modifier un départ =====
select th.keep('m', public.bus_book(th.u(1)::uuid, '[{"seat":10,"name":"Awa"}]', 0)); select th.as_user(th.u(7));
select th.expect_error($q$select public.bus_update_departure(th.u(1)::uuid, th.u(2)::uuid, now() + interval '72 hours', now() + interval '77 hours', 6000)$q$, 'trop petit', 'autocar trop petit pour les sièges vendus');
select th.expect_error($q$select public.bus_update_departure(th.u(1)::uuid, th.u(4)::uuid, now() + interval '72 hours', now() + interval '77 hours', 6000)$q$, 'approuvé', 'autocar non approuvé refusé');
select th.expect_error($q$select public.bus_update_departure(th.u(2)::uuid, th.u(1)::uuid, now() + interval '72 hours', now() + interval '77 hours', 6000)$q$, 'introuvable', 'pas le départ d''une autre compagnie');
select th.expect_error($q$select public.bus_update_departure(th.u(1)::uuid, th.u(1)::uuid, now() + interval '2 hours', now() + interval '8 hours', 6000)$q$, 'déjà pris', 'même autocar sur deux trajets : refusé');
select th.check_true(public.bus_update_departure(th.u(1)::uuid, th.u(1)::uuid, (select departs_at from public.bus_departures where id = th.u(1)::uuid), now() + interval '78 hours', 9000) = 0, 'prix changé sans toucher aux billets vendus');
select th.check_true(public.bus_update_departure(th.u(1)::uuid, th.u(1)::uuid, now() + interval '18 hours', now() + interval '23 hours', 9000) = 1, 'horaire déplacé : un billet concerné'); reset role;
select th.expect(1, 'autocar:', 'Nouvel horaire%remboursé à 100 %%', 'voyageur prévenu du nouvel horaire'); set role authenticated;
select th.as_user(th.u(1)); select th.check_true((select free_cancel and refund_now = 6000 and total_fcfa = 6000 and change_fee = 0 from public.bus_my_bookings() where id = th.id('m')), 'déplacé d''une heure ou plus : annulation à 100 %, modification gratuite');
select th.check_true(public.bus_cancel_booking(th.id('m')) = 6000, 'remboursé en entier à 18 h du départ');
select th.as_user(th.u(2)); select th.expect_error($q$select public.bus_assign_driver(th.u(1)::uuid, th.u(4)::uuid)$q$, 'non rattaché', 'chauffeur inconnu refusé');
select th.expect_error($q$select public.bus_remove_driver(th.u(5)::uuid)$q$, 'encore un départ', 'chauffeur encore affecté : non retiré');

-- ===== Arrivée, chiffres, départ de l'équipe =====
select th.as_user(th.u(5)); select public.bus_start_departure(th.u(3)::uuid); select th.check_true(public.bus_complete_departure(th.u(3)::uuid) = 11500, 'arrivée : compagnie payée net de 8 %');
select th.as_user(th.u(2)); select th.check_true((select done = 1 and seats_done = 50 and sold_done = 2 and net_fcfa = 11500 + 5520 and upcoming = 1 and held_fcfa = 0 from public.bus_company_stats(30)), 'tableau de bord exact');
select public.bus_company_profile('Cie Un SA', '0700', 'Adjamé'); select public.bus_team_remove(th.u(7)::uuid); select public.bus_remove_driver(th.u(5)::uuid);
select th.as_user(th.u(7)); select th.check_true(public.bus_my_company() is null and (select count(*) from public.bus_company_departures()) = 0, 'retiré de l''équipe : plus aucun accès');
reset role; update public.profiles set status = 'bloque' where id = th.u(6)::uuid; set role authenticated; select th.as_user(th.u(6)); select th.check_true(not public.bus_can_run(th.u(1)::uuid), 'agent bloqué : plus aucun contrôle');
-- ===== SOS annulé =====
select th.as_user(th.u(1)); select public.sec_sos_send(); select public.sec_sos_cancel(); reset role;
select th.expect(9, 'sos:', 'SOS annulé : Awa Voyageuse%', 'l''équipe voit que le SOS est annulé');
select th.check_true((select count(*) from public.notifications where profile_id = th.u(9)::uuid and topic like 'sos:%' and title like 'ALERTE%') = 0, 'l''alerte d''origine est remplacée');
select th.check_true((select sum(balance_fcfa) from public.wallets where profile_id in (select th.u(n)::uuid from unnest(array[1,2,3]) n)) + (select coalesce(sum(commission_fcfa), 0) from public.bus_bookings where passenger_id = th.u(1)::uuid) + (select sum(total_fcfa) from public.bus_bookings where passenger_id = th.u(1)::uuid and status = 'confirme') = 200000, 'aucun franc perdu ni créé');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 14 PASSENT ==='; end $$;
