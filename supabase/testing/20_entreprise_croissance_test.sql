-- Tests réels du Lot 19, deuxième partie (compte entreprise commun, Croissance).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000201' || n::text $$;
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
grant execute on all functions in schema th to anon, authenticated;
create function th.ord(p_k text default null) returns public.corp_orders language sql security definer as $$ select o from public.corp_orders o where p_k is null or op_id = th.id(p_k) order by created_at desc limit 1 $$;
create function th.sums(p uuid) returns bigint language sql security definer as $$ select coalesce(sum(amount_fcfa), 0)::bigint from public.wallet_entries where profile_id = p $$;
grant execute on all functions in schema th to anon, authenticated;
-- 1 patronne, 2 collaborateur, 3 responsable, 4 tiers, 5 chauffeur, 6 compagnie, 7 fondateur, 8 croissance, 9 admin
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'ent' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225070888888' || n, 'city', 'Zoukougbeu')
from (values (1,'Paule Patronne'),(2,'Cedric Collab'),(3,'Rita Responsable'),(4,'Tiers Curieux'),(5,'Chauffeur Test'),(6,'Patron Cie'),(7,'Fondatrice Vingt'),(8,'Croissance Vingt'),(9,'Admin Vingt')) x(n, nm);
update public.profiles set staff_role = (array['fondateur', 'croissance', 'admin'])[right(id::text, 1)::int - 6]::staff_role where id in (th.u(7)::uuid, th.u(8)::uuid, th.u(9)::uuid);
insert into public.profile_roles (profile_id, role, status) values (th.u(5)::uuid, 'chauffeur_vtc', 'actif'), (th.u(5)::uuid, 'conducteur_covoiturage', 'actif'), (th.u(6)::uuid, 'compagnie', 'actif');
select public.wallet_post(th.u(1)::uuid, 1000000, 'recharge_simulee', 'essai', null);
insert into public.bus_companies (id, owner_id, name) values (th.u(6)::uuid, th.u(6)::uuid, 'Cie Vingt');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.u(1)::uuid, th.u(6)::uuid, 'ENT1', 'Grand', 50, true), (th.u(2)::uuid, th.u(6)::uuid, 'ENT2', 'Grand', 50, true);
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) select th.u(n)::uuid, th.u(6)::uuid, th.u(n)::uuid, 'Abidjan', 'Bouaké', now() + make_interval(hours => h), now() + make_interval(hours => h + 5), pr from (values (1, 72, 6000), (2, 96, 9000)) x(n, h, pr);
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa) select th.u(n)::uuid, th.u(5)::uuid, 'Abidjan', 'Bouaké', now() + make_interval(days => 2 + n), 3, 5000 from generate_series(1, 2) n;
create function th.bus(p_dep int, p_seat int) returns jsonb language sql as $$ select jsonb_build_object('p_departure', th.u(p_dep), 'p_seats', jsonb_build_array(jsonb_build_object('seat', p_seat, 'name', 'Cedric Collab', 'phone', '')), 'p_baggage_extra', 0) $$;
create function th.vtc() returns jsonb language sql as $$ select '{"p_pickup":"Plateau","p_dropoff":"Cocody","p_category":"eco","p_stops":[],"p_at":null,"p_name":null,"p_phone":null}'::jsonb $$;
grant execute on all functions in schema th to anon, authenticated;
create temp table g0 as select 0::bigint g; grant all on g0 to authenticated;
set role authenticated; select th.as_user(th.u(7)); insert into g0 select gap_fcfa from public.fin_overview(); delete from g0 where g = 0 and (select count(*) from g0) > 1;

-- ===== Création, invitations =====
select th.as_user(th.u(1)); select th.expect_error($q$select public.corp_rules(null, null, '{vtc}')$q$, 'Enregistrez', 'règles : entreprise à créer d''abord');
select public.fret_company_save('Rizerie Vingt', null); select th.keep('c', (select id from public.corp_accounts()));
select public.fret_company_invite('ent2@test.ci', 100000); select public.fret_company_invite('ent3@test.ci', 500000);
select th.expect(2, 'entreprise:', 'Rizerie Vingt vous invite%Voyager et expédier%/entreprise', 'invitation : bonne page');
select th.as_user(th.u(2)); select th.check_true((select status = 'invite' and total_fcfa is null and balance_fcfa is null from public.corp_accounts()) and (select count(*) from public.corp_choices('vtc')) = 0, 'invité : ne paie pas encore');
select th.expect_error($q$select public.corp_order(th.id('c'), 'vtc', th.vtc())$q$, 'ne faites pas partie', 'invité : achat refusé');
select public.fret_company_answer(th.id('c'), true); select th.as_user(th.u(3)); select public.fret_company_answer(th.id('c'), true);
select th.as_user(th.u(1)); select public.corp_member_role(th.u(3)::uuid, 'responsable'); select th.expect(3, 'fonction:', '%responsable%/entreprise', 'responsable prévenue');
select th.expect_error($q$select public.corp_member_role(th.u(2)::uuid, 'roi')$q$, 'inconnue', 'fonction inventée'); select th.expect_error($q$select public.corp_member_role(th.u(4)::uuid, 'responsable')$q$, 'introuvable', 'fonction : pas un tiers');

-- ===== Chaque service, payé par l'entreprise =====
select th.as_user(th.u(2)); select th.check_true((select name = 'Rizerie Vingt' and left_fcfa = 100000 and threshold_fcfa is null from public.corp_choices('vtc')), 'choix proposé au paiement');
create temp table r as select public.corp_order(th.id('c'), 'vtc', th.vtc(), 'Rendez-vous client') j; grant all on r to authenticated;
select th.check_true((select j->>'status' = 'fait' and j->>'label' = 'VTC Plateau → Cocody' and (j->>'amount')::int = 1900 from r), 'VTC : payé, prix exact');
select th.check_true(th.bal(2) = 0 and th.bal(1) = 998100, 'VTC : l''entreprise paie, le collaborateur ne paie rien');
select th.check_true((select count(*) = 2 from public.wallet_entries where profile_id = auth.uid()), 'pas de trace de l''essai de prix dans le Wallet');
select th.check_true((select count(*) = 1 from public.vtc_rides where passenger_id = auth.uid()), 'une seule course créée');
reset role; select th.check_true((select count(*) = 1 from public.wallet_entries where profile_id = th.u(1)::uuid and kind = 'entreprise' and label = 'VTC Plateau → Cocody — Cedric Collab'), 'l''entreprise voit qui a voyagé');
select th.keep('vtc', (select id from public.vtc_rides where passenger_id = th.u(2)::uuid)); set role authenticated; select th.as_user(th.u(2));
select public.vtc_cancel_ride(th.id('vtc')); select th.check_true(th.bal(2) = 0 and th.bal(1) = 1000000 and (th.ord('vtc')).returned_fcfa = 1900, 'VTC annulé : tout revient à l''entreprise');

select public.corp_order(th.id('c'), 'autocar', th.bus(1, 2)); select th.keep('bus', (th.ord()).op_id);
select th.check_true(th.bal(2) = 0 and th.bal(1) = 994000 and (th.ord()).label = 'Autocar Abidjan → Bouaké', 'autocar : payé par l''entreprise');
select th.expect_error($q$select public.bus_change(th.id('bus'), th.u(2)::uuid, array[2], 3000)$q$, 'insuffisant', 'billet plus cher : le supplément est au collaborateur');
reset role; select public.wallet_post(th.u(2)::uuid, 5000, 'recharge_simulee', 'essai', null); set role authenticated; select th.as_user(th.u(2));
select public.bus_change(th.id('bus'), th.u(2)::uuid, array[2], 3000); select th.check_true(th.bal(2) = 2000 and th.bal(1) = 994000, 'supplément payé par le collaborateur');
select public.bus_change(th.id('bus'), th.u(1)::uuid, array[2], -3000); select th.check_true(th.bal(2) = 5000 and th.bal(1) = 994000, 'retour au prix de départ : son supplément lui revient');
select public.bus_change(th.id('bus'), th.u(2)::uuid, array[2], 3000); select public.bus_cancel_booking(th.id('bus')); select th.check_true(th.bal(2) = 5000 and th.bal(1) = 1000000, 'annulé : 6 000 à l''entreprise, 3 000 au collaborateur');

select public.corp_order(th.id('c'), 'covoiturage', jsonb_build_object('p_trip', th.u(1), 'p_seats', 1, 'p_from', 'Abidjan', 'p_to', 'Bouaké', 'p_luggage', 'petit', 'p_needs', '[]'::jsonb, 'p_series', false)); select th.keep('cov', (th.ord()).op_id);
select th.check_true(th.bal(2) = 5000 and th.bal(1) = 995000, 'covoiturage : payé par l''entreprise');
select public.carpool_cancel_booking(th.id('cov')); select th.check_true(th.bal(2) = 5000 and th.bal(1) = 1000000, 'covoiturage annulé : entreprise remboursée');
select public.corp_order(th.id('c'), 'covoiturage', jsonb_build_object('p_trip', th.u(2), 'p_seats', 1, 'p_from', 'Abidjan', 'p_to', 'Bouaké')); select th.keep('cov2', (th.ord()).op_id);
reset role; select public.carpool_refund(th.id('cov2'), 2500, 'annulee_passager'); set role authenticated; select th.as_user(th.u(2));
select th.check_true(th.bal(2) = 5000 and th.bal(1) = 997500 and (th.ord('cov2')).returned_fcfa = 2500, 'remboursement partiel : rendu à l''entreprise');

select public.corp_order(th.id('c'), 'colis', jsonb_build_object('p_departure', th.u(1), 'p_recipient_name', 'Koffi Destin', 'p_recipient_phone', '0708091011', 'p_weight', 5, 'p_size', 'petit', 'p_service', 'standard', 'p_tier', 'standard', 'p_declared', 20000, 'p_forbidden_ack', true, 'p_pickup', null,
  'p_delivery', jsonb_build_object('mode', 'domicile', 'zone', 'Commerce', 'address', 'Rue 12 porte 3', 'landmark', 'Pharmacie', 'name', 'Koffi Destin', 'phone', '0708091011', 'date', to_char(current_date + 4, 'YYYY-MM-DD'), 'hour', '10'))); select th.keep('col', (th.ord()).op_id);
select th.check_true(th.bal(2) = 5000 and th.bal(1) = 997500 - (th.ord('col')).paid_fcfa and (select total_fcfa = (th.ord('col')).paid_fcfa from public.colis_parcels where id = th.id('col')), 'colis avec livraison : tout est payé par l''entreprise');
select public.colis_cancel(th.id('col')); select th.check_true(th.bal(2) = 5000 and th.bal(1) = 997500, 'colis annulé : entreprise remboursée');
reset role; insert into public.profile_roles (profile_id, role, status) values (th.u(6)::uuid, 'operateur_tp', 'actif'); insert into public.tp_operators (profile_id, name) values (th.u(6)::uuid, 'Reseau Vingt');
insert into public.tp_lines (id, operator_id, code, mode, first_time, last_time, frequency_min, fare_fcfa, status) values (th.u(1)::uuid, th.u(6)::uuid, 'V20', 'bus', '05:00', '22:00', 15, 300, 'publiee'); select th.keep('lig', th.u(1)::uuid); set role authenticated; select th.as_user(th.u(2));
select public.corp_order(th.id('c'), 'transports', jsonb_build_object('p_kind', 'ticket', 'p_target', th.id('lig'), 'p_start', null, 'p_expected', (select fare_fcfa from public.tp_lines where id = th.id('lig')))); select th.keep('tp', (th.ord()).op_id);
select th.check_true(th.bal(2) = 5000 and (th.ord()).label like 'Titre %', 'titre de transport : payé par l''entreprise'); select public.tp_refund(th.id('tp')); select th.check_true(th.bal(2) = 5000 and th.bal(1) = 997500, 'titre remboursé : entreprise remboursée');
reset role; update public.profiles set id_verified = true where id = th.u(2)::uuid; insert into public.profile_roles (profile_id, role, status) values (th.u(5)::uuid, 'loueur', 'actif'); insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status) values (th.u(1)::uuid, th.u(5)::uuid, 'voiture', 'ENT LOC', 'Yaris', 'Abidjan', 'Cocody', 20000, 50000, 'publiee'); 
insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review) select th.u(5)::uuid, 'vehicule', th.u(1), l, th.u(5) || '/' || gen_random_uuid() || '.pdf', 'application/pdf', 10, current_date + 300, 'initial' from unnest(array['Carte grise', 'Assurance', 'Visite technique']) l; set role authenticated; select th.as_user(th.u(2));
select public.corp_order(th.id('c'), 'location', jsonb_build_object('p_vehicle', th.u(1), 'p_start', current_date + 5, 'p_end', current_date + 6, 'p_with_driver', false, 'p_license', 'PC-12345', 'p_license_ok', true, 'p_expected', 90000)); select th.keep('loc', (th.ord()).op_id);
select th.check_true(th.bal(2) = 5000 and th.bal(1) = 907500 and (th.ord('loc')).paid_fcfa = 90000, 'location : prix et caution payés par l''entreprise');
reset role; select public.rental_settle(th.id('loc'), 0, 10000, 'terminee'); set role authenticated; select th.as_user(th.u(2));
select th.check_true(th.bal(2) = 5000 and th.bal(1) = 947500 and (th.ord('loc')).returned_fcfa = 40000, 'caution rendue à l''entreprise, moins la part gardée');
select th.as_user(th.u(7)); select th.check_true((select gap_fcfa = (select g from g0 limit 1) and entries_gap_fcfa = 0 from public.fin_overview()), 'comptabilité de Transvia : écart inchangé');

-- ===== Règles =====
select th.as_user(th.u(2)); select th.check_true((select spent_fcfa = 52500 from public.corp_accounts()), 'dépensé ce mois-ci : remboursements déduits');
select th.as_user(th.u(1)); select public.fret_company_cap(th.u(2)::uuid, 54000);
select th.as_user(th.u(2)); select th.expect_error($q$select public.corp_order(th.id('c'), 'vtc', th.vtc())$q$, 'il vous reste 1500', 'plafond du collaborateur');
select th.check_true((select count(*) = 1 from public.vtc_rides where passenger_id = auth.uid()) and th.bal(2) = 5000, 'achat refusé : rien créé, rien débité');
select th.as_user(th.u(1)); select public.fret_company_cap(th.u(2)::uuid, 500000); select public.corp_rules(53000, null, array['vtc', 'autocar', 'fret']);
select th.as_user(th.u(2)); select th.expect_error($q$select public.corp_order(th.id('c'), 'vtc', th.vtc())$q$, 'budget mensuel', 'budget de l''entreprise');
select th.check_true((select count(*) from public.corp_choices('colis')) = 0, 'service non pris en charge : pas proposé');
select th.expect_error($q$select public.corp_order(th.id('c'), 'covoiturage', jsonb_build_object('p_trip', th.u(1), 'p_seats', 1, 'p_from', 'Abidjan', 'p_to', 'Bouaké'))$q$, 'ne prend pas en charge', 'service non pris en charge : refusé');
select th.expect_error($q$select public.corp_order(th.id('c'), 'fret', '{}')$q$, 'inconnu', 'Fret : par sa page'); select th.expect_error($q$select public.corp_order(th.id('c'), 'magie', '{}')$q$, 'inconnu', 'service inventé');
select th.expect_error($q$select public.corp_rules(null, null, '{vtc}')$q$, 'Enregistrez', 'un collaborateur ne change pas les règles');
select th.expect_error($q$select public.corp_order(th.id('c'), 'autocar', th.bus(1, 99))$q$, 'invalide', 'erreur du service : message d''origine');

-- ===== Accords =====
select th.as_user(th.u(1)); select public.corp_rules(null, 5000, array['vtc', 'autocar', 'fret']);
select th.as_user(th.u(2)); truncate r; insert into r select public.corp_order(th.id('c'), 'autocar', th.bus(1, 3), 'Formation à Bouaké'); select th.keep('q', (select (j->>'request')::uuid from r));
select th.check_true((select j->>'status' = 'attente' and (j->>'amount')::int = 6000 from r) and th.bal(1) = 947500 and (select count(*) from public.bus_booking_seats where departure_id = th.u(1)::uuid and seat_no = 3) = 0, 'au-dessus du seuil : demande envoyée, rien réservé ni débité');
select th.expect(1, 'accord:', 'Accord demandé : 6 000 FCFA | Cedric Collab · Autocar%/entreprise', 'patronne prévenue'); select th.expect(3, 'accord:', 'Accord demandé%', 'responsable prévenue de la demande');
select th.expect_error($q$select public.corp_decide(th.id('q'), true)$q$, 'introuvable', 'un collaborateur ne décide pas'); select th.expect_error($q$select public.corp_use(th.id('q'))$q$, 'introuvable', 'pas d''achat sans accord');
select th.as_user(th.u(4)); select th.expect_error($q$select public.corp_decide(th.id('q'), true)$q$, 'introuvable', 'un tiers ne décide pas'); select th.check_true((select count(*) from public.corp_requests_list()) = 0, 'un tiers ne voit rien');
select th.as_user(th.u(3)); select th.check_true((select can_decide and who = 'Cedric Collab' and reason = 'Formation à Bouaké' from public.corp_requests_list()), 'responsable : voit la demande');
select th.expect_error($q$select public.corp_decide(th.id('q'), false)$q$, 'motif', 'refus sans motif'); select public.corp_decide(th.id('q'), true); select th.expect(2, 'accord:', 'Accord donné%48 h%/entreprise', 'collaborateur prévenu');
select th.expect_error($q$select public.corp_decide(th.id('q'), true)$q$, 'déjà traitée', 'une seule décision'); select th.expect_error($q$select public.corp_use(th.id('q'))$q$, 'introuvable', 'accord personnel');
reset role; update public.bus_departures set price_fcfa = 6500 where id = th.u(1)::uuid; set role authenticated; select th.as_user(th.u(2)); select th.expect_error($q$select public.corp_use(th.id('q'))$q$, 'au-dessus du montant accordé', 'prix augmenté : nouvel accord');
reset role; update public.bus_departures set price_fcfa = 6000 where id = th.u(1)::uuid; update public.corp_requests set decided_at = now() - interval '49 hours' where id = th.id('q'); set role authenticated; select th.as_user(th.u(2)); select th.expect_error($q$select public.corp_use(th.id('q'))$q$, '48 h', 'accord expiré'); select th.check_true((select status = 'expiree' and not usable from public.corp_requests_list()), 'accord expiré : affiché');
reset role; update public.corp_requests set decided_at = now() where id = th.id('q'); set role authenticated; select th.as_user(th.u(2));
select th.check_true((select usable from public.corp_requests_list()), 'accord utilisable'); select th.check_true(public.corp_use(th.id('q'))->>'status' = 'fait' and th.bal(1) = 941500 and th.bal(2) = 5000, 'accord utilisé : réservé et payé');
select th.expect_error($q$select public.corp_use(th.id('q'))$q$, 'déjà utilisé', 'accord utilisable une fois');
select th.as_user(th.u(3)); truncate r; insert into r select public.corp_order(th.id('c'), 'autocar', th.bus(1, 6)); select th.expect_error($q$select public.corp_decide((select (j->>'request')::uuid from r), true)$q$, 'propre demande', 'responsable : pas d''accord à soi-même');
select public.corp_request_cancel((select (j->>'request')::uuid from r)); select th.expect_error($q$select public.corp_request_cancel((select (j->>'request')::uuid from r))$q$, 'déjà traitée', 'demande annulée une fois');
select th.as_user(th.u(1)); select th.check_true(public.corp_order(th.id('c'), 'autocar', th.bus(1, 7))->>'status' = 'fait' and th.bal(1) = 935500, 'propriétaire : pas d''accord à demander, payé une seule fois'); select th.keep('own', (th.ord()).op_id);
select public.bus_cancel_booking(th.id('own')); select th.check_true(th.bal(1) = 941500 and (th.ord('own')).returned_fcfa = 6000, 'propriétaire : remboursement compté une seule fois');

-- ===== Fret : même compte =====
create function pg_temp.fret() returns uuid language sql as $$ select public.fret_create('Abidjan', 'Bouaké', 'Zone 4 rue des usines', 'Marché de gros', current_date + 3, (enum_range(null::fret_cargo_type))[1], 'plateau', 'Sacs de riz', 1000, 5, 'Koffi Destin', '0708091011', (select id from public.corp_accounts() where status = 'actif'), false) $$;
select th.as_user(th.u(2)); select th.expect_error($q$select pg_temp.fret()$q$, 'l''accord de votre entreprise', 'Fret au-dessus du seuil : accord obligatoire');
select th.expect_error($q$select public.corp_ask_fret(th.id('c'), 4000, 'Du riz')$q$, 'ne demande pas', 'Fret : accord inutile sous le seuil'); select public.corp_ask_fret(th.id('c'), 400000, 'Vingt sacs de riz');
select th.as_user(th.u(1)); select public.corp_decide((select id from public.corp_requests_list() where service = 'fret'), true, 'Ok');
select th.as_user(th.u(2)); select th.check_true((select not usable from public.corp_requests_list() where service = 'fret'), 'accord Fret : utilisé depuis la page Fret'); select pg_temp.fret();
select th.check_true((select status = 'utilisee' from public.corp_requests_list() where service = 'fret') and th.bal(2) = 5000 and th.bal(1) < 941500, 'Fret : accord utilisé, entreprise débitée'); select th.expect_error($q$select pg_temp.fret()$q$, 'l''accord de votre entreprise', 'Fret : un accord par expédition');

-- ===== Relevés =====
select th.as_user(th.u(1)); select th.check_true((select sum(cost_fcfa) from public.corp_rows(th.id('c'), current_date - 1, current_date + 1)) = 1000000 - th.bal(1), 'relevé = ce que l''entreprise a vraiment payé');
select th.check_true((select sum(cost_fcfa) from public.corp_totals(th.id('c'), current_date - 1, current_date + 1)) = 1000000 - th.bal(1) and (select total_fcfa = 1000000 - th.bal(1) and balance_fcfa = th.bal(1) from public.corp_accounts()), 'totaux exacts, Fret compris');
select th.check_true((select count(*) = 2 and bool_or(role = 'responsable') from public.corp_people()), 'liste des collaborateurs');
select th.as_user(th.u(2)); select th.check_true((select bool_and(who = 'Cedric Collab') from public.corp_rows(th.id('c'), current_date - 1, current_date + 1)) and (select count(*) from public.corp_people()) = 0, 'collaborateur : ses dépenses seulement');
select th.as_user(th.u(3)); select th.check_true((select count(distinct who) = 2 from public.corp_totals(th.id('c'), current_date - 1, current_date + 1)) and (select balance_fcfa is null and total_fcfa > 0 from public.corp_accounts()), 'responsable : toutes les dépenses, pas le solde du Wallet');
select th.as_user(th.u(4)); select th.expect_error($q$select * from public.corp_rows(th.id('c'), current_date, current_date)$q$, 'ne faites pas partie', 'tiers : pas de relevé'); select th.expect_error($q$select * from public.corp_totals(th.id('c'), current_date, current_date)$q$, 'ne faites pas partie', 'tiers : pas de totaux');
select th.as_user(th.u(9)); select th.expect_error($q$select * from public.corp_rows(th.id('c'), current_date, current_date)$q$, 'ne faites pas partie', 'Admin : ne voit pas les comptes entreprise');
select th.as_user(th.u(1)); select public.fret_company_remove(th.id('c'), th.u(2)::uuid); select th.as_user(th.u(2)); select th.expect_error($q$select public.corp_order(th.id('c'), 'vtc', th.vtc())$q$, 'ne faites pas partie', 'collaborateur retiré : ne paie plus');
reset role; select th.keep('last', (select op_id from public.corp_orders where label like 'Autocar%' and profile_id = th.u(2)::uuid and returned_fcfa = 0)); create temp table s1 as select th.bal(1) b; grant select on s1 to authenticated; set role authenticated; select th.as_user(th.u(2)); select public.bus_cancel_booking(th.id('last'));
select th.check_true(th.bal(1) = (select b + 6000 from s1) and th.bal(2) = 5000, 'parti de l''entreprise : le remboursement lui revient quand même');
select th.expect_error('select * from public.' || t, 'permission denied', 'fermé : ' || t) from unnest(array['corp_orders', 'corp_requests', 'growth_campaigns', 'growth_sends', $f$corp_run('vtc', '{}')$f$, $f$corp_buy(null, 'vtc', '{}', '', 1)$f$, $f$corp_check(null, null, 'vtc', 1)$f$, 'corp_spent(null)', $f$growth_audience('tous', null)$f$]) t;
select th.as_user(th.u(7)); select th.check_true((select gap_fcfa = (select g from g0 limit 1) and entries_gap_fcfa = 0 from public.fin_overview()), 'comptabilité : toujours juste');

-- ===== Croissance =====
select th.as_user(th.u(9)); select th.expect_error('select * from public.' || f, 'Réservé', 'Admin : ' || f) from unnest(array['growth_list()', 'growth_overview(current_date, current_date)', $f$growth_count('tous')$f$, $f$growth_save(null, 'abc', 'abc', 'vtc', 'lien', null, '', '', 0)$f$]) f;
select th.as_user(th.u(8)); create function pg_temp.camp(p_code text, p_aud text, p_val text default null, p_page text default 'vtc') returns uuid language sql as $$ select public.growth_save(null, 'Campagne ' || p_code, p_code, p_page, p_aud, p_val, 'Roulez en VTC', 'Essayez une course cette semaine', 50000) $$;
select th.expect_error($q$select pg_temp.camp('é!', 'lien')$q$, 'Code', 'code invalide'); select th.expect_error($q$select pg_temp.camp('abc', 'clients', 'x')$q$, 'service', 'clients : service obligatoire'); select th.expect_error($q$select pg_temp.camp('abc', 'role', 'x')$q$, 'rôle', 'rôle inconnu'); select th.expect_error($q$select pg_temp.camp('abc', 'tous', null, 'ailleurs')$q$, 'page', 'page inconnue');
select th.keep('k', pg_temp.camp('VTC-Noel', 'sans_achat')); select th.expect_error($q$select pg_temp.camp('vtc-noel', 'lien')$q$, 'déjà pris', 'code unique');
select th.check_true(public.growth_visit('vtc-noel') is null, 'lien inactif avant validation'); select public.growth_submit(th.id('k')); select th.expect(7, 'campagne-a-valider:', 'Campagne à valider%/admin/croissance', 'fondateur prévenu');
select th.expect_error($q$select public.growth_decide(th.id('k'), true)$q$, 'Fondateur', 'la Croissance ne valide pas ses campagnes'); select th.expect_error($q$select public.growth_save(th.id('k'), 'abc', 'abc', 'vtc', 'lien', null, '', '', 0)$q$, 'ne peut plus', 'pas de changement pendant la validation');
select th.as_user(th.u(4)); select public.growth_promo(false); select th.as_user(th.u(7)); select th.expect_error($q$select public.growth_decide(th.id('k'), false)$q$, 'motif', 'refus motivé'); select public.growth_decide(th.id('k'), false, 'Titre à revoir'); select th.expect(8, 'campagne-decision:', 'Campagne refusée%Titre à revoir%', 'auteur prévenu');
select th.as_user(th.u(8)); select public.growth_save(th.id('k'), 'Campagne VTC', 'vtc-noel', 'vtc', 'sans_achat', null, 'Votre première course', 'Essayez le VTC', 60000); select public.growth_submit(th.id('k'));
create temp table n0 as select public.growth_count('sans_achat') n; grant select on n0 to authenticated;
select th.as_user(th.u(7)); select th.check_true(public.growth_decide(th.id('k'), true) = (select n from n0) and (select n from n0) > 0, 'envoyée au nombre annoncé'); select th.check_true(th.last(4, 'campagne:') is null, 'refus des offres respecté'); select th.check_true(th.last(2, 'campagne:') is null, 'déjà client : pas dans la cible'); select th.expect(5, 'campagne:', 'Votre première course | Essayez le VTC | /vtc', 'message reçu');
select th.check_true(public.growth_count('sans_achat') = 0, 'pas deux messages en 3 jours'); select th.expect_error($q$select public.growth_decide(th.id('k'), true)$q$, 'déjà traitée', 'une seule validation');
set role anon; select th.as_user(null); select th.check_true(public.growth_visit('VTC-noel') = '/vtc' and public.growth_visit('vtc-noel') = '/vtc' and public.growth_visit('rien') is null, 'lien public : page d''arrivée'); select th.expect_error('select * from public.growth_list()', 'permission denied', 'visiteur : pas de campagnes');
reset role; insert into auth.users (id, email, raw_user_meta_data) values ('00000000-0000-0000-0000-000000002021', 'ent21@test.ci', '{"full_name":"Venue Du Lien","src":"vtc-noel"}'), ('00000000-0000-0000-0000-000000002022', 'ent22@test.ci', '{"full_name":"Lien Faux","src":"nimporte"}');
select th.check_true((select count(*) = 1 from public.growth_signups where campaign_id = th.id('k')) and (select count(*) = 2 from public.profiles where id::text like '%00000000202_'), 'inscription rattachée à la campagne, jamais bloquée');
select public.wallet_post(p, 10000, 'recharge_simulee', 'x', null) from unnest(array['00000000-0000-0000-0000-000000002021', th.u(5)]::uuid[]) p; set role authenticated;
select th.as_user('00000000-0000-0000-0000-000000002021'); select public.vtc_book('Plateau', 'Cocody', 'eco'); reset role; update public.notifications set read_at = now() where topic like 'campagne:%' and profile_id = th.u(5)::uuid; set role authenticated; select th.as_user(th.u(5));
select public.vtc_book('Plateau', 'Cocody', 'eco');
select th.as_user(th.u(8)); select th.check_true((select sent = (select n from n0) and buyers = 1 and volume_fcfa = 1900 and visits = 2 and signups = 1 and new_buyers = 1 and new_volume_fcfa = 1900 and cost_fcfa = 60000 from public.growth_list() where id = th.id('k')), 'résultats exacts de la campagne');
select th.check_true((select from_campaigns = 1 and new_accounts >= 11 and activated >= 3 and promo_off = 1 and cities::text like '%Zoukougbeu%' from public.growth_overview(current_date - 1, current_date)), 'vue d''ensemble');
select public.growth_cost(th.id('k'), 75000); select public.growth_stop(th.id('k')); select th.expect_error($q$select public.growth_stop(th.id('k'))$q$, 'en cours', 'arrêt une seule fois');
set role anon; select th.check_true(public.growth_visit('vtc-noel') = '/vtc', 'campagne finie : le lien marche encore'); reset role; select th.check_true((select sum(visits) = 2 from public.growth_visits where campaign_id = th.id('k')), 'campagne finie : visites non comptées');
select th.check_true((select array_agg(distinct p.proname::text order by p.proname::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'execute') and p.prorettype <> 'trigger'::regtype) @> array['growth_visit'] and not has_function_privilege('anon', 'public.corp_order(uuid,text,jsonb,text)', 'execute'), 'visiteur : une seule fonction ouverte');
select th.check_true((select count(*) = 0 from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity), 'toutes les tables protégées');
\echo '=== LOT 19 (deuxième partie) : TOUS LES CONTRÔLES PASSENT ==='
