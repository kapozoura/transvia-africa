-- Tests réels du Lot 35 (messages VTC, responsabilité colis, taux de réponse).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000350' || n::text $$;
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
begin if p_cond is not true then raise exception 'ECHEC %', p_label; end if; raise notice 'OK   %', p_label; end $$;
create table th.ids (k text primary key, v uuid); grant all on th.ids to anon, authenticated;
create function th.id(p_k text) returns uuid language sql security definer as $$ select v from th.ids where k = p_k $$;
create function th.bal(n int) returns bigint language sql security definer as $$ select balance_fcfa from public.wallets where profile_id = th.u(n)::uuid $$;
create function th.last(n int) returns text language sql security definer as $$ select title || ' | ' || body || ' | ' || link from public.notifications where profile_id = th.u(n)::uuid order by id desc limit 1 $$;
grant execute on all functions in schema th to anon, authenticated;
-- 1 client, 2 chauffeur, 3 autre chauffeur, 4 patron de compagnie, 5 coursier, 6 point relais, 7 admin, 8 conducteur, 9 curieux
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'msg' || n || '@test.ci', jsonb_build_object('full_name', 'Msg' || n || ' Nom', 'phone', '+225072244555' || n) from generate_series(1, 9) n;
update public.profiles set staff_role = 'admin' where id = th.u(7)::uuid;
insert into public.vtc_rides (id, ref, passenger_id, driver_id, category, pickup, dropoff, distance_km, price_fcfa, pin, status) values (th.u(1)::uuid, 'T35A', th.u(1)::uuid, th.u(2)::uuid, 'standard', 'Cocody', 'Plateau', 5, 2000, '4821', 'acceptee'), (th.u(2)::uuid, 'T35B', th.u(9)::uuid, null, 'standard', 'Cocody', 'Plateau', 5, 2000, '1111', 'demande');
set role authenticated;
select th.as_user(th.u(1));
select public.vtc_send(th.u(1)::uuid, ' Je suis devant la pharmacie '); select th.check_true(th.last(2) = 'Message de Msg1 | Je suis devant la pharmacie | /vtc/messages/' || th.u(1), 'le chauffeur est prévenu');
select th.expect_error(format('select public.vtc_send(%L, ''Mon code est 48 21'')', th.u(1)), 'Ne donnez pas le code', 'le code ne part pas par message');
select th.expect_error(format('select public.vtc_send(%L, ''Appelez le 07 22 44 55 51'')', th.u(1)), 'Pas de numéro', 'pas de numéro');
select th.expect_error(format('select public.vtc_send(%L, ''  '')', th.u(1)), '1 à 500', 'message vide');
select th.as_user(th.u(9)); select th.expect_error(format('select public.vtc_send(%L, ''Bonjour'')', th.u(2)), 'fermée', 'pas encore de chauffeur'); select th.expect_error(format('select public.vtc_send(%L, ''Bonjour'')', th.u(1)), 'introuvable', 'pas un curieux');
select th.check_true((select count(*) = 0 from public.vtc_thread(th.u(1)::uuid)) and (select count(*) = 0 from public.vtc_talks(array[th.u(1)::uuid])), 'un curieux ne lit rien');
select th.expect_error('select * from public.vtc_messages', 'permission denied', 'table fermée');
select th.as_user(th.u(2)); select th.check_true((select unread = 1 and as_driver and other_name = 'Msg1' and open from public.vtc_talks(array[th.u(1)::uuid])), 'un message non lu');
select public.vtc_send(th.u(1)::uuid, 'J''arrive dans 5 minutes, immeuble 4821'); select th.check_true((select count(*) = 2 from public.vtc_thread(th.u(1)::uuid)), 'deux messages'); select th.check_true((select unread = 0 from public.vtc_talks(array[th.u(1)::uuid])), 'lu après ouverture');
select th.as_user(th.u(7)); select th.check_true((select count(*) = 0 from public.vtc_thread(th.u(1)::uuid)), 'l''équipe ne lit pas sans signalement');
reset role; insert into public.sec_incidents (ref, service, object_id, trip_label, reporter_id, target_id, by_passenger, kind, description) values ('SIG-T35', 'vtc', th.u(1)::uuid, 'x', th.u(1)::uuid, th.u(2)::uuid, true, 'retard', 'texte de test'); set role authenticated;
select th.check_true((select count(*) = 2 from public.vtc_thread(th.u(1)::uuid)), 'l''équipe lit après un signalement');
reset role; update public.vtc_rides set driver_id = th.u(3)::uuid where id = th.u(1)::uuid; set role authenticated;
select th.as_user(th.u(3)); select th.check_true((select count(*) = 0 from public.vtc_thread(th.u(1)::uuid)), 'le nouveau chauffeur ne voit pas l''ancienne conversation');
select th.as_user(th.u(2)); select th.expect_error(format('select public.vtc_send(%L, ''Allo'')', th.u(1)), 'introuvable', 'l''ancien chauffeur n''écrit plus');
reset role; update public.vtc_rides set status = 'terminee', ended_at = now() - interval '2 hours' where id = th.u(1)::uuid; set role authenticated;
select th.as_user(th.u(1)); select public.vtc_send(th.u(1)::uuid, 'J''ai oublié mon sac, code 4821'); reset role;
update public.vtc_rides set ended_at = now() - interval '25 hours' where id = th.u(1)::uuid; set role authenticated;
select th.expect_error(format('select public.vtc_send(%L, ''Encore moi'')', th.u(1)), 'fermée', 'fermée après 24 h');

-- réclamation colis : compagnie 4, coursier 5, relais 6
reset role;
insert into public.bus_companies (id, owner_id, name) values (th.u(4)::uuid, th.u(4)::uuid, 'Cie Colis');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.u(4)::uuid, th.u(4)::uuid, 'CL35', 'Grand', 10, true);
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa, status) values (th.u(4)::uuid, th.u(4)::uuid, th.u(4)::uuid, 'Bouaké', 'Abidjan', now() - interval '2 days', now() - interval '43 hours', 6000, 'termine');
insert into public.colis_relays (id, owner_id, name, city, zone, address, hours, phone, status) values (th.u(6)::uuid, th.u(6)::uuid, 'Relais Six', 'Bouaké', 'Centre', 'Rue 1, porte 2', '8 h', '0700000006', 'publie');
create function th.parcel(n int, p_ref text) returns void language sql security definer as $$
  insert into public.colis_parcels (id, ref, sender_id, departure_id, recipient_name, recipient_phone, weight_kg, size, tier, declared_value_fcfa, transport_fcfa, insurance_fcfa, total_fcfa, status, place, otp, company_net_fcfa, commission_fcfa)
  values (th.u(n)::uuid, p_ref, th.u(1)::uuid, th.u(4)::uuid, 'Dest', '0700000009', 3, 'petit', 'standard', 20000, 3000, 500, 5700, 'livre', 'destinataire', '123456', 2640, 360);
  insert into public.colis_events (parcel_id, status, note) values (th.u(n)::uuid, 'depose', 'x');
  insert into public.colis_legs (parcel_id, kind, relay_id, city, zone, address, contact_name, contact_phone, fee_fcfa, status, courier_id, courier_net_fcfa, relay_net_fcfa) values (th.u(n)::uuid, 'collecte', th.u(6)::uuid, 'Bouaké', 'Centre', 'Rue 1', 'x', '0700000006', 700, 'terminee', null, 416, 200), (th.u(n)::uuid, 'livraison', null, 'Abidjan', 'Cocody', 'Rue 2', 'x', '0700000009', 1000, 'terminee', th.u(5)::uuid, 880, 0) $$;
select th.parcel(1, 'TVC-T35A'); select th.parcel(2, 'TVC-T35B'); select th.parcel(3, 'TVC-T35C');
grant execute on all functions in schema th to anon, authenticated; set role authenticated;
select th.as_user(th.u(1)); insert into th.ids select 'k1', public.colis_open_claim(th.u(1)::uuid, 'endommage', 'Carton écrasé');
select th.check_true(th.last(4) like 'Réclamation sur un colis : donnez votre version | TVC-T35A | /colis/reclamations' and th.last(5) like 'Réclamation sur%' and th.last(6) like 'Réclamation sur%', 'compagnie, coursier et relais prévenus');
select th.check_true((select string_agg(party || ':' || coalesce(name, '-'), ',' order by party) = 'compagnie:Cie Colis,coursier:-,relais:Relais Six' and bool_and(got_fcfa is null and profile_id is null) from public.colis_claim_parties(array[th.id('k1')])), 'le client voit les intervenants, sans nom de coursier ni somme');
select th.expect_error(format('select public.colis_claim_reply(%L, ''Je réponds'')', th.id('k1')), 'introuvable', 'le client ne répond pas à sa réclamation');
select th.as_user(th.u(9)); select th.expect_error(format('select public.colis_claim_reply(%L, ''Je réponds'')', th.id('k1')), 'introuvable', 'ni un inconnu');
select th.check_true((select count(*) = 0 from public.colis_claims_for_me()), 'un inconnu ne voit rien');
select th.as_user(th.u(5)); select th.check_true((select ref = 'TVC-T35A' and party = 'coursier' and my_reply is null from public.colis_claims_for_me()), 'le coursier voit la réclamation');
select public.colis_claim_reply(th.id('k1'), 'Le carton était déjà écrasé'); select public.colis_claim_reply(th.id('k1'), 'Le carton était déjà écrasé à la gare');
select th.check_true((select my_reply like '%à la gare' from public.colis_claims_for_me()), 'réponse modifiable');
select th.check_true(th.last(1) like 'Réponse à votre réclamation | TVC-T35A | /colis' and th.last(7) like 'Réponse à une réclamation colis%', 'client et équipe prévenus');
select th.expect_error(format('select public.colis_judge_claim(%L, true, 5000, ''x'', ''coursier'', %L, true)', th.id('k1'), th.u(5)), 'Réservé', 'le coursier ne décide pas');
select th.as_user(th.u(7)); select th.check_true((select count(*) filter (where body is not null) = 1 and sum(got_fcfa) = 2640 + 880 + 200 from public.colis_claim_parties(array[th.id('k1')])), 'l''équipe voit réponses et sommes');
select th.expect_error(format('select public.colis_judge_claim(%L, true, 5000, ''x'', null, null, true)', th.id('k1')), 'Indiquez qui', 'responsable obligatoire');
select th.expect_error(format('select public.colis_judge_claim(%L, true, 5000, ''x'', ''relais'', %L, true)', th.id('k1'), th.u(5)), 'n''a pas eu le colis', 'pas un faux intervenant');
reset role; insert into public.wallets (profile_id) select th.u(n)::uuid from generate_series(4, 6) n on conflict do nothing; select public.wallet_post(th.u(n)::uuid, 10000, 'recharge_simulee', 'x', null) from generate_series(4, 6) n; set role authenticated; select th.as_user(th.u(7));
create temp table b0 as select th.bal(1) c, th.bal(5) k;
select public.colis_judge_claim(th.id('k1'), true, 5000, 'Écrasé pendant la livraison', 'coursier', th.u(5)::uuid, true);
select th.check_true((select th.bal(1) = c + 5000 and th.bal(5) = k - 880 from b0), 'client indemnisé, reprise limitée à ce que le coursier a reçu');
reset role; select th.check_true((select courier_net_fcfa = 0 from public.colis_legs where parcel_id = th.u(1)::uuid and kind = 'livraison') and (select fault = 'coursier' and charged_fcfa = 880 and fault_profile_id = th.u(5)::uuid from public.colis_claims where id = th.id('k1')), 'part et responsable enregistrés'); set role authenticated;
select th.check_true(th.last(5) like '%repris sur votre Wallet | TVC-T35A. Écrasé%' and th.last(4) like '%vous n''êtes pas responsable | TVC-T35A |%', 'chacun connaît la suite');
select th.expect_error(format('select public.colis_judge_claim(%L, true, 5000, ''x'', ''aucun'', null, false)', th.id('k1')), 'déjà traitée', 'une seule décision');
select th.as_user(th.u(5)); select th.check_true((select at_fault and charged_fcfa = 880 and decision_note is not null from public.colis_claims_for_me()), 'le responsable lit le motif'); select th.expect_error(format('select public.colis_claim_reply(%L, ''Trop tard'')', th.id('k1')), 'déjà décidée', 'plus de réponse après');
select th.as_user(th.u(4)); select th.check_true((select not at_fault and decision_note is null from public.colis_claims_for_me()), 'les autres ne lisent pas le motif');
-- compagnie avec coursier salarié
reset role; update public.colis_legs set company_id = th.u(4)::uuid where parcel_id = th.u(2)::uuid and kind = 'livraison'; set role authenticated;
select th.as_user(th.u(1)); insert into th.ids select 'k2', public.colis_open_claim(th.u(2)::uuid, 'altere', 'Colis ouvert'); insert into th.ids select 'k3', public.colis_open_claim(th.u(3)::uuid, 'altere', 'Colis ouvert');
select th.as_user(th.u(7)); select th.check_true((select count(*) = 2 and max(got_fcfa) = 3520 from public.colis_claim_parties(array[th.id('k2')])), 'coursier salarié : c''est sa compagnie');
select public.colis_judge_claim(th.id('k2'), true, 3000, 'Ouvert en gare', 'compagnie', th.u(4)::uuid, true);
reset role; select th.check_true((select company_net_fcfa = 0 from public.colis_parcels where id = th.u(2)::uuid) and (select courier_net_fcfa = 520 from public.colis_legs where parcel_id = th.u(2)::uuid and kind = 'livraison'), 'reprise sur la gare puis sur la livraison'); set role authenticated;
create temp table b1 as select th.bal(6) r;
select public.colis_judge_claim(th.id('k3'), false, null, 'Rien ne le montre', 'aucun', null, true);
select th.check_true((select th.bal(6) = r from b1), 'refus : rien n''est repris');
reset role; select th.check_true((select sum(amount_fcfa) from public.wallet_entries e where e.profile_id = th.u(4)::uuid) = th.bal(4), 'journal exact');

-- taux de réponse : 8 conducteur
insert into public.profile_roles (profile_id, role, status) values (th.u(8)::uuid, 'conducteur_covoiturage', 'actif');
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa, meeting_point) values (th.u(8)::uuid, th.u(8)::uuid, 'Abidjan', 'Bouaké', now() + interval '5 days', 3, 5000, 'Gare');
create function th.msg(n int, d boolean, h numeric) returns void language sql security definer as $$ insert into public.carpool_messages (trip_id, passenger_id, from_driver, body, created_at) values (th.u(8)::uuid, th.u(n)::uuid, d, 'x', now() - h * interval '1 hour') $$;
select th.msg(1, false, 72), th.msg(1, true, 70), th.msg(2, false, 60), th.msg(2, true, 56);
select th.check_true((select asked = 2 and rate is null from public.carpool_reply_facts(th.u(8)::uuid)), 'moins de trois conversations : rien');
select th.msg(3, false, 50), th.msg(9, false, 3);
select th.check_true((select asked = 3 and rate = 67 and hours = 3.0 from public.carpool_reply_facts(th.u(8)::uuid)), 'deux réponses sur trois, le message récent attend');
select th.msg(3, true, 10);
select th.check_true((select rate = 67 from public.carpool_reply_facts(th.u(8)::uuid)), 'une réponse après 24 h ne compte pas');
set role authenticated; select th.as_user(th.u(1)); select th.check_true((select rate = 67 from public.carpool_reply_rates(array[th.u(8)::uuid])), 'le client voit le taux');
select th.expect_error(format('select * from public.carpool_reply_facts(%L)', th.u(8)), 'permission denied', 'calcul interne fermé');
reset role; set role anon; select th.as_user(null); select th.expect_error('select * from public.vtc_talks(''{}'')', 'permission denied', 'rien pour un visiteur');
reset role; drop table b0, b1;
drop schema th cascade;
