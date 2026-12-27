-- Tests réels du Lot 23 (VTC rattaché au billet, favoris, signature, annonce retirée, relevé du loueur).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000207' || n::text $$;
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
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'pap' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225070888888' || n) from (values (1,'Awa Voyageuse'),(2,'Ben Voisin'),(3,'Curieux'),(4,'Chauffeur Quatre'),(5,'Loueur Lo'),(6,'Patron Cie'),(9,'Modo')) x(n, nm);
insert into public.profile_roles (profile_id, role, status) values (th.u(5)::uuid, 'loueur', 'actif'), (th.u(6)::uuid, 'compagnie', 'actif'), (th.u(4)::uuid, 'chauffeur_vtc', 'actif'), (th.u(2)::uuid, 'loueur', 'actif');
update public.profiles set staff_role = 'fondateur' where id = th.u(9)::uuid; select public.wallet_post(th.u(n)::uuid, 300000, 'recharge_simulee', 'essai', null) from unnest(array[1, 2, 5]) n; update public.profiles set id_verified = true where id in (th.u(1)::uuid, th.u(2)::uuid);
insert into public.bus_companies (id, owner_id, name) values (th.u(6)::uuid, th.u(6)::uuid, 'Cie Lot23'); insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) select th.u(n)::uuid, th.u(6)::uuid, 'PAP' || n, 'Grand', 50, true from generate_series(1, 4) n;
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) select th.u(n)::uuid, th.u(6)::uuid, th.u(n)::uuid, o, d, date_trunc('hour', now()) + make_interval(days => j), date_trunc('hour', now()) + make_interval(days => j, hours => 5), 6000 from (values (1, 'Abidjan', 'Bouaké', 2), (2, 'Bouaké', 'Abidjan', 3), (3, 'Abidjan', 'Bouaké', 4), (4, 'Bouaké', 'Korhogo', 2)) x(n, o, d, j);
insert into public.vtc_vehicles (id, owner_id, plate, model, category, seats, approved) values (th.u(4)::uuid, th.u(4)::uuid, 'PAPVTC', 'Yaris', 'eco', 4, true);
create function th.seat(n int) returns jsonb language sql as $$ select jsonb_build_array(jsonb_build_object('seat', n, 'name', 'Test')) $$;
create function th.ride(k text) returns public.vtc_rides language sql security definer as $$ select r from public.vtc_rides r where id = th.id(k) $$;
create function th.dep(n int) returns timestamptz language sql security definer as $$ select departs_at from public.bus_departures where id = th.u(n)::uuid $$;
create function th.gap() returns text language sql security definer as $$ select sum(paid - refunded - partners - held - margin)::text from public.fin_ops where payer_id in (th.u(1)::uuid, th.u(2)::uuid) $$;
grant execute on all functions in schema th to anon, authenticated;

-- ===== VTC rattaché au billet =====
set role authenticated; select th.as_user(th.u(1)); select th.keep('b1', public.bus_book(th.u(1)::uuid, th.seat(1), 0)); select th.keep('b2', public.bus_book(th.u(2)::uuid, th.seat(1), 0)); select th.keep('b4', public.bus_book(th.u(4)::uuid, th.seat(1), 0));
select th.check_true((select can_go and not can_back and station_zone is null and rides = '[]' from public.bus_ride_options(th.id('b1'))), 'départ d''Abidjan : VTC vers la gare seulement'); select th.check_true((select can_back and not can_go from public.bus_ride_options(th.id('b2'))), 'arrivée à Abidjan : VTC depuis la gare'); select th.check_true((select not can_go and not can_back from public.bus_ride_options(th.id('b4'))), 'Bouaké → Korhogo : pas de VTC');
select th.expect_error($q$select * from public.bus_ride_quote(th.id('b4'), 'aller', 'Cocody', 'Adjamé')$q$, 'seulement à Abidjan', 'refus clair hors d''Abidjan'); select th.expect_error($q$select * from public.bus_ride_quote(th.id('b1'), 'aller', 'Cocody', null)$q$, 'Zone', 'quartier de la gare à indiquer');
select th.as_user(th.u(6)); select th.expect_error($q$select public.bus_station_set('Lune')$q$, 'Quartier inconnu', 'quartier de gare inventé'); select public.bus_station_set('Adjamé'); select th.check_true(public.bus_station_get() = 'Adjamé', 'la compagnie indique le quartier de sa gare'); select th.as_user(th.u(3)); select th.expect_error($q$select public.bus_station_set('Cocody')$q$, 'Réservé', 'pas un inconnu');
select th.expect_error($q$select * from public.bus_ride_quote(th.id('b1'), 'aller', 'Cocody')$q$, 'introuvable', 'pas sur le billet d''un autre');
select th.as_user(th.u(1)); select th.check_true((select count(*) = 6 and bool_and(pickup = 'Cocody' and dropoff = 'Adjamé' and at = th.dep(1) - interval '45 minutes' - make_interval(mins => (ceil(minutes / 5.0) * 5)::int)) from public.bus_ride_quote(th.id('b1'), 'aller', 'Cocody', 'Yopougon')), 'gare de la compagnie imposée, arrivée 45 min avant le départ');
select th.expect_error($q$select * from public.bus_ride_quote(th.id('b1'), 'aller', 'Adjamé')$q$, 'même quartier', 'déjà à côté de la gare');
select set_config('th.b', th.bal(1)::text, false); select th.keep('r1', public.bus_ride_book(th.id('b1'), 'aller', 'Cocody', null, 'eco')); select th.check_true(th.bal(1) = current_setting('th.b')::int - (th.ride('r1')).price_fcfa and (th.ride('r1')).scheduled_at < th.dep(1) - interval '45 minutes', 'VTC programmé et payé'); select th.expect_error($q$select public.bus_ride_book(th.id('b1'), 'aller', 'Cocody', null, 'eco')$q$, 'déjà un VTC', 'un seul par trajet');
select th.keep('r2', public.bus_ride_book(th.id('b2'), 'retour', 'Cocody', null, 'eco')); select th.check_true((th.ride('r2')).scheduled_at = th.dep(2) + interval '5 hours 20 minutes' and (th.ride('r2')).pickup = 'Adjamé', 'retour : 20 min après l''arrivée'); select th.check_true((select jsonb_array_length(rides) = 1 and rides->0->>'kind' = 'aller' from public.bus_ride_options(th.id('b1'))), 'VTC visible sur le billet');
-- chauffeur trouvé, puis l'autocar bouge
reset role; update public.vtc_rides set status = 'acceptee', driver_id = th.u(4)::uuid, vehicle_id = th.u(4)::uuid where id in (th.id('r1'), th.id('r2')); select set_config('th.at', (th.ride('r1')).scheduled_at::text, false);
set role authenticated; select th.as_user(th.u(6)); select public.bus_report_delay(th.u(1)::uuid, 40); select th.check_true((th.ride('r1')).scheduled_at = current_setting('th.at')::timestamptz + interval '40 minutes' and (th.ride('r1')).status = 'acceptee', 'retard de 40 min : le VTC suit, même chauffeur');
select th.expect(1, 'vtc-autocar:', 'Votre VTC suit l''autocar : %', 'voyageur prévenu'); select th.expect(4, 'vtc-autocar:', 'Nouvelle heure : %', 'chauffeur prévenu');
select public.bus_update_departure(th.u(2)::uuid, th.u(2)::uuid, th.dep(1) - interval '5 hours 30 minutes', th.dep(1) - interval '30 minutes', 6000); select th.check_true((th.ride('r2')).status = 'demande' and (th.ride('r2')).driver_id is null and (th.ride('r2')).scheduled_at = th.dep(1) - interval '10 minutes', 'nouvel horaire sur une autre course du chauffeur : on en cherche un autre'); select th.expect(4, 'vtc-autocar:' || th.id('r2'), 'Course programmée retirée%', 'chauffeur prévenu du retrait');
-- changement de billet, annulation, départ annulé
select th.as_user(th.u(1)); select public.bus_change(th.id('b1'), th.u(3)::uuid, '{4}', 0); select th.check_true((th.ride('r1')).scheduled_at::date = th.dep(3)::date, 'billet déplacé : VTC déplacé');
set role authenticated; select th.as_user(th.u(1)); select set_config('th.b', th.bal(1)::text, false); select public.bus_cancel_booking(th.id('b1')); select th.check_true((th.ride('r1')).status = 'annulee_passager' and (th.ride('r1')).refunded_fcfa = (th.ride('r1')).price_fcfa and th.bal(1) = current_setting('th.b')::int + 6500 + (th.ride('r1')).price_fcfa, 'billet annulé : VTC annulé et rendu'); select th.expect(1, 'vtc-autocar:' || th.id('r1'), 'VTC annulé avec votre billet%', 'voyageur prévenu de l''annulation');
select th.keep('b3', public.bus_book(th.u(3)::uuid, th.seat(5), 0)); select th.keep('r3', public.bus_ride_book(th.id('b3'), 'aller', 'Cocody', null, 'eco')); reset role; update public.vtc_rides set status = 'acceptee', driver_id = th.u(4)::uuid, vehicle_id = th.u(4)::uuid, scheduled_at = now() + interval '1 hour' where id = th.id('r3');
set role authenticated; select th.as_user(th.u(6)); select public.bus_cancel_departure(th.u(3)::uuid); select th.check_true((th.ride('r3')).refunded_fcfa = (th.ride('r3')).price_fcfa, 'départ annulé par la compagnie : VTC rendu en entier, même à moins de 2 h');
select th.as_user(th.u(1)); reset role; update public.vtc_rides set launched = true, status = 'acceptee', driver_id = th.u(4)::uuid, vehicle_id = th.u(4)::uuid where id = th.id('r2'); select set_config('th.at', (th.ride('r2')).scheduled_at::text, false); set role authenticated; select th.as_user(th.u(6)); select public.bus_report_delay(th.u(2)::uuid, 30); select th.check_true((th.ride('r2')).scheduled_at::text = current_setting('th.at'), 'chauffeur déjà parti : heure inchangée'); select th.expect(1, 'vtc-autocar:' || th.id('r2'), 'Horaire de l''autocar modifié, VTC déjà en route%', 'voyageur averti');
-- code promo et entreprise
reset role; insert into public.adv_codes (code, name, percent, max_fcfa, services, budget_fcfa, starts_on, ends_on, status, author_id) values ('LOT23', 'Essai', 10, 5000, '{vtc}', 100000, current_date - 1, current_date + 5, 'active', th.u(9)::uuid); insert into public.fret_companies (id, owner_id, name) values (th.u(5)::uuid, th.u(5)::uuid, 'SARL Lot23');
set role authenticated; select th.as_user(th.u(5)); select th.keep('b5', public.bus_book(th.u(1)::uuid, th.seat(9), 0)); select th.check_true((select j->>'status' = 'fait' from public.corp_order(th.u(5)::uuid, 'vtc', jsonb_build_object('p_booking', th.id('b5'), 'p_kind', 'aller', 'p_zone', 'Marcory', 'p_station', null, 'p_category', 'eco')) j), 'payé par l''entreprise'); select th.check_true((select jsonb_array_length(rides) = 1 from public.bus_ride_options(th.id('b5'))), 'et rattaché au billet');
select th.as_user(th.u(2)); select th.keep('b6', public.bus_book(th.u(1)::uuid, th.seat(10), 0)); select th.check_true((select (j->>'discount')::int > 0 from public.adv_order('vtc', jsonb_build_object('p_booking', th.id('b6'), 'p_kind', 'aller', 'p_zone', 'Marcory', 'p_station', null, 'p_category', 'eco'), 'LOT23') j), 'avec un code promo');
select th.check_true(th.gap() = '0', 'comptes : aucun écart');

-- ===== Favoris =====
select th.as_user(th.u(1)); select th.keep('f1', public.fav_save(null, 'personne', 'Koffi', '07 08 09 10 11')); select th.keep('f2', public.fav_save(null, 'adresse', 'Maison', '0700000000', 'Abidjan', 'Cocody', 'Rue des Jardins 12', 'Portail bleu'));
select th.check_true((select count(*) = 2 and bool_or(phone = '0708091011') and bool_or(zone = 'Cocody' and phone is null) from public.favorites), 'une personne et une adresse'); select th.expect_error($q$select public.fav_save(null, 'personne', 'koffi', '0708091011')$q$, 'déjà enregistré', 'pas de doublon');
select th.expect_error($q$select public.fav_save(null, 'adresse', 'Bureau', null, 'Abidjan', 'Lune', 'Rue 1234')$q$, 'quartier', 'quartier inventé'); select th.expect_error($q$select public.fav_save(null, 'adresse', 'Bureau', null, 'Paris', 'X', 'Rue 1234')$q$, 'non desservie', 'ville inconnue'); select th.expect_error($q$select public.fav_save(null, 'personne', 'Koffi', 'abc')$q$, 'téléphone', 'téléphone invalide');
select public.fav_save(th.id('f2'), 'adresse', 'Maison', null, 'Bouaké', 'Commerce', 'Avenue 5 porte 2'); select th.check_true((select city = 'Bouaké' from public.favorites where id = th.id('f2')), 'modification');
select th.as_user(th.u(2)); select th.check_true((select count(*) = 0 from public.favorites), 'chacun ne voit que les siens'); select th.expect_error($q$select public.fav_remove(th.id('f1'))$q$, 'introuvable', 'ni ne les retire'); select th.expect_error($q$insert into public.favorites (profile_id, kind, name) values (th.u(2)::uuid, 'personne', 'X')$q$, 'permission denied', 'pas d''écriture directe'); select th.as_user(th.u(1)); select public.fav_remove(th.id('f1')); select th.check_true((select count(*) = 1 from public.favorites), 'retrait');
select public.fav_save(null, 'personne', 'Ami ' || n) from generate_series(1, 29) n; select th.expect_error($q$select public.fav_save(null, 'personne', 'Trop')$q$, 'Trente', 'trente au maximum');

-- ===== Signature =====
select th.keep('c1', public.colis_send(th.u(1)::uuid, 'Koffi', '0708091011', 2, 'petit', 'standard', 'standard', 5000, true)); reset role; update public.colis_parcels set status = 'arrive', place = 'gare_arrivee' where id = th.id('c1'); select set_config('th.ref', ref, false), set_config('th.otp', otp, false) from public.colis_parcels where id = th.id('c1');
set role authenticated; select th.as_user(th.u(6)); select th.expect_error($q$select public.colis_deliver_signed('gare', th.u(1)::uuid, current_setting('th.ref'), null, '000', 'Koffi', 'M10 10L20 20L30 10')$q$, 'Code de retrait', 'signature sans le bon code : refusée'); select th.expect_error($q$select public.colis_deliver_signed('gare', th.u(1)::uuid, current_setting('th.ref'), null, current_setting('th.otp'), 'Koffi', '<script>alert(1)</script>')$q$, 'illisible', 'rien d''autre qu''un tracé'); select th.expect_error($q$select public.colis_deliver_signed('gare', th.u(1)::uuid, current_setting('th.ref'), null, current_setting('th.otp'), '', 'M10 10L20 20L30 10')$q$, 'nom de la personne', 'nom du signataire demandé');
select th.check_true(public.colis_deliver_signed('gare', th.u(1)::uuid, current_setting('th.ref'), null, current_setting('th.otp'), 'Koffi Yao', 'M10 10L20 20L30 10') > 0, 'remis contre le code et signé'); select th.check_true((select count(*) = 0 from public.colis_signature_list(array[th.id('c1')])), 'la gare ne relit pas la signature');
select th.as_user(th.u(1)); select th.check_true((select name = 'Koffi Yao' and path like 'M10%' from public.colis_signature_list(array[th.id('c1')])), 'l''expéditrice la voit'); select th.as_user(th.u(2)); select th.check_true((select count(*) = 0 from public.colis_signature_list(array[th.id('c1')])), 'pas un autre client'); select th.expect_error('select * from public.colis_signatures', 'permission denied', 'table fermée');
select th.as_user(th.u(1)); select th.keep('c2', public.colis_send(th.u(1)::uuid, 'Koffi', '0708091011', 2, 'petit', 'standard', 'standard', 5000, true)); reset role; update public.colis_parcels set status = 'arrive', place = 'gare_arrivee' where id = th.id('c2'); select set_config('th.ref', ref, false), set_config('th.otp', otp, false) from public.colis_parcels where id = th.id('c2'); set role authenticated; select th.as_user(th.u(6)); select th.check_true(public.colis_deliver_signed('gare', th.u(1)::uuid, current_setting('th.ref'), null, current_setting('th.otp'), '', '') > 0, 'sans signature : le code suffit'); select th.expect_error($q$select public.colis_deliver_signed('gare', th.u(1)::uuid, current_setting('th.ref'), null, current_setting('th.otp'))$q$, 'déjà remis', 'jamais remis deux fois');

-- ===== Location : retrait et relevé =====
reset role; insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status) values (th.u(1)::uuid, th.u(5)::uuid, 'voiture', 'PAP LOC', 'Kia', 'Abidjan', 'Cocody', 20000, 50000, 'publiee');
set role authenticated; select th.as_user(th.u(1)); select th.keep('l1', public.rental_request(th.u(1)::uuid, current_date, current_date + 1, false, 'PC-12345', true, 90000)); select set_config('th.code', public.rental_my_code(th.id('l1')), false);
select th.expect_error($q$select public.rental_retire_vehicle(th.u(1)::uuid)$q$, 'introuvable', 'le locataire ne retire rien'); select th.as_user(th.u(5)); select th.expect_error($q$select public.rental_retire_vehicle(th.u(1)::uuid)$q$, 'en cours ou à venir', 'pas pendant une location');
select public.rental_accept(th.id('l1')); reset role; select set_config('th.code', handover_code, false) from public.rental_bookings where id = th.id('l1'); set role authenticated; select public.rental_handover(th.id('l1'), current_setting('th.code'), 100, ''); select public.rental_confirm_return(th.id('l1'), 200, '');
select th.check_true((select count(*) = 1 and sum(net_fcfa) = 36000 and sum(commission_fcfa) = 4000 and min(days) = 2 from public.rental_statement(current_date)), 'relevé du mois : 40 000 loués, 36 000 reçus'); select th.check_true((select count(*) = 0 from public.rental_statement((current_date - interval '2 months')::date)), 'autre mois : vide');
select public.rental_retire_vehicle(th.u(1)::uuid); select th.check_true((select status = 'retiree' from public.rental_vehicles where id = th.u(1)::uuid) and coalesce(th.last(9, 'valider:' || th.u(1)), '') not like '%PAP LOC%', 'annonce retirée, équipe non dérangée'); select th.expect_error($q$select public.rental_update_vehicle(th.u(1)::uuid, 20000, 0, true)$q$, 'introuvable', 'plus modifiable'); select th.expect_error($q$select public.rental_retire_vehicle(th.u(1)::uuid)$q$, 'introuvable', 'pas deux fois');
select th.as_user(th.u(1)); select th.check_true((select count(*) = 0 from public.rental_search('Abidjan', current_date + 5, current_date + 6) where id = th.u(1)::uuid) and (select model = 'Kia' from public.rental_vehicles where id = th.u(1)::uuid), 'invisible à la recherche, mais toujours lisible dans la location passée');
select th.as_user(th.u(2)); select th.check_true(public.rental_add_vehicle('voiture', 'PAP LOC', 'Kia', 'Abidjan', 'Cocody', '', false, 20000, 0, true, null) is not null, 'même plaque publiée par un nouveau propriétaire'); select th.expect_error($q$select public.rental_add_vehicle('voiture', 'PAP LOC', 'Kia', 'Abidjan', 'Cocody', '', false, 20000, 0, true, null)$q$, 'déjà enregistrée', 'mais une seule annonce active par plaque');
select th.as_user(th.u(9)); select th.expect_error($q$select public.rental_decide_vehicle(th.u(1)::uuid, true)$q$, 'introuvable', 'l''équipe ne republie pas une annonce retirée');
reset role; select th.check_true((select string_agg(distinct p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'execute') and p.prorettype <> 'trigger'::regtype) = 'colis_track,fret_track,growth_visit,sec_shared,sup_create,tp_passages,tp_plan,tp_visible,vis_goods,vis_rentals,vis_trips,vis_vtc', 'aucune fonction de plus pour les visiteurs'); select th.check_true((select bool_and(relrowsecurity) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'), 'toutes les tables protégées');
\echo '=== LOT 23 : TOUS LES CONTRÔLES PASSENT ==='
