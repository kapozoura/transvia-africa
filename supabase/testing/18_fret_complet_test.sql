-- Tests réels du Lot 18 (Fret complet).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000181' || n::text $$;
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
create function th.m(p_k text) returns public.fret_missions language sql security definer as $$ select x from public.fret_missions x where id = th.id(p_k) $$;
create function th.move(p_k text, p_days int) returns void language sql security definer as $$ update public.fret_missions set pickup_date = current_date + p_days where id = th.id(p_k) $$;
create function th.otp(p_k text) returns text language sql security definer as $$ select otp from public.fret_missions where id = th.id(p_k) $$;
create function th.papers(p_owner int, p_truck uuid, p_exp int) returns void language sql security definer as $$
  insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review)
  select th.u(p_owner)::uuid, 'vehicule', p_truck::text, l, th.u(p_owner) || '/' || gen_random_uuid() || '.pdf', 'application/pdf', 10, case when l <> 'Carte grise' then current_date + p_exp end, 'initial' from unnest(array['Carte grise', 'Assurance', 'Visite technique']) l $$;
create function th.ask(p_from text, p_to text, p_days int, p_kg int default 10000, p_m3 numeric default 40, p_offers boolean default false, p_company uuid default null) returns uuid language sql as $$
  select public.fret_create(p_from, p_to, 'Zone industrielle', 'Marché de gros', current_date + p_days, 'generales', 'semi', 'Sacs de riz', p_kg, p_m3, 'Awa Traoré', '0701020304', p_company, p_offers) $$;
create function th.offer(p_m text, p_price int) returns uuid language sql security definer as $$ select id from public.fret_offers where mission_id = th.id(p_m) and price_fcfa = p_price $$;
create function th.claim(p_m text) returns uuid language sql security definer as $$ select id from public.fret_claims where mission_id = th.id(p_m) and status = 'ouvert' order by created_at desc limit 1 $$;
grant execute on all functions in schema th to anon, authenticated;
create temp table avant as select 0::bigint r; grant all on avant to authenticated;

-- 1 patron de flotte, 2 chauffeur salarié, 3 cliente, 4 collaborateur, 5 curieux, 6 indépendant, 7 second salarié, 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'fre' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507666666' || n)
from (values (1,'Patrice Patron'),(2,'Salif Salarie'),(3,'Claire Cliente'),(4,'Colin Collegue'),(5,'Curieux Tiers'),(6,'Ibrahim Independant'),(7,'Sekou Second'),(9,'Admin Dixhuit')) x(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
insert into public.profile_roles (profile_id, role, status) values (th.u(1)::uuid, 'flotte_fret', 'actif'), (th.u(2)::uuid, 'chauffeur_fret_salarie', 'actif'), (th.u(7)::uuid, 'chauffeur_fret_salarie', 'actif'), (th.u(6)::uuid, 'chauffeur_fret', 'actif');
select public.wallet_post(th.u(3)::uuid, 5000000, 'recharge_simulee', 'essai', null);

-- ===== Rôles et camions =====
select th.check_true((select required_docs from public.role_catalog where role = 'chauffeur_fret_salarie') = array['Permis C'], 'chauffeur salarié : seul le permis est demandé');
set role authenticated;
select th.as_user(th.u(5)); select th.expect_error($q$select public.fret_add_truck('FL1', 'Actros', 'semi', 90, 30000)$q$, 'non activé', 'camion : rôle obligatoire');
select th.as_user(th.u(2)); select th.expect_error($q$select public.fret_add_truck('FL1', 'Actros', 'semi', 90, 30000)$q$, 'non activé', 'un salarié n''enregistre pas de camion');
select th.as_user(th.u(1)); select th.expect_error($q$select public.fret_add_truck('FL1', 'Actros', 'semi', 90, 100)$q$, '500', 'charge utile trop faible refusée');
select th.keep('t1', public.fret_add_truck('fl 1', 'Actros', 'semi', 90, 30000)); select th.keep('t2', public.fret_add_truck('FL 2', 'Volvo FH', 'semi', 80, 25000));
select th.expect(9, 'valider:', 'Véhicule à valider%', 'équipe prévenue du camion');
select th.as_user(th.u(6)); select th.keep('t6', public.fret_add_truck('IND 6', 'Renault', 'semi', 90, 30000));
reset role; select th.papers(1, th.id('t1'), 200); select th.papers(1, th.id('t2'), 200); select th.papers(6, th.id('t6'), 200); set role authenticated;
select th.as_user(th.u(9)); select public.fret_approve_truck(th.id(k), true) from unnest(array['t1', 't2', 't6']) k;
select th.expect(1, 'valider:', 'Validé par Transvia%/fret/flotte', 'patron prévenu dans son espace flotte');
select th.expect(6, 'valider:', 'Validé par Transvia%/fret/chauffeur', 'indépendant prévenu dans son espace');

-- ===== Flotte et chauffeurs =====
select th.as_user(th.u(6)); select th.expect_error($q$select public.fret_fleet_save('X corp')$q$, 'non activé', 'flotte : rôle obligatoire');
select th.as_user(th.u(1)); select th.expect_error($q$select public.fret_driver_invite('fre2@test.ci')$q$, 'nom', 'inviter : flotte à nommer d''abord');
select public.fret_fleet_save('CargoLine CI');
select th.expect_error($q$select public.fret_driver_invite('fre5@test.ci')$q$, 'Aucun chauffeur', 'inviter : chauffeur validé seulement');
select th.expect_error($q$select public.fret_driver_invite('fre1@test.ci')$q$, 'vous-même', 'on ne s''invite pas soi-même');
select public.fret_driver_invite('FRE2@test.ci');
select th.expect_error($q$select public.fret_driver_invite('fre2@test.ci')$q$, 'déjà', 'double invitation refusée');
select th.expect(2, 'flotte-fret:', 'CargoLine CI vous propose%', 'chauffeur invité prévenu');
select th.check_true((select phone from public.fret_fleet_people(current_date - 30, current_date)) is null, 'téléphone caché avant l''accord du chauffeur');
select th.as_user(th.u(5)); select th.expect_error($q$select public.fret_driver_answer(th.u(1)::uuid, true)$q$, 'introuvable', 'un tiers ne répond pas');
select th.as_user(th.u(2)); select th.check_true((select status = 'proposee' and name = 'CargoLine CI' from public.fret_my_fleets()), 'proposition visible par le chauffeur');
select public.fret_driver_answer(th.u(1)::uuid, true); select th.expect(1, 'chauffeur-fret:', 'Chauffeur ajouté%', 'patron prévenu de l''accord');

-- ===== Prix fixe, flotte =====
select th.as_user(th.u(3)); select th.keep('m1', th.ask('Abidjan', 'Bouaké', 2));
select th.check_true((th.m('m1')).paid and th.bal(3) = 5000000 - (th.m('m1')).price_fcfa, 'prix fixe : payé tout de suite');
select th.expect(1, 'offre-fret:', 'Nouvelle mission%/fret/flotte', 'flotte prévenue');
select th.expect(6, 'offre-fret:', 'Nouvelle mission%/fret/chauffeur', 'indépendant prévenu');
select th.as_user(th.u(5)); select th.check_true((select count(*) from public.fret_open_missions()) = 0, 'sans rôle : aucune demande visible');
select th.as_user(th.u(1)); select th.check_true((select jsonb_array_length(trucks) = 2 and back is null and net_fcfa = price_fcfa - round(price_fcfa * 0.08) from public.fret_open_missions() where id = th.id('m1')), 'demande visible avec les deux camions possibles et le net');
select th.expect_error($q$select public.fret_accept(th.id('m1'), th.id('t1'))$q$, 'chauffeur', 'patron sans rôle de chauffeur : doit choisir un chauffeur');
select th.expect_error($q$select public.fret_accept(th.id('m1'), th.id('t1'), th.u(7)::uuid)$q$, 'flotte', 'chauffeur hors flotte refusé');
select th.expect_error($q$select public.fret_accept(th.id('m1'), th.id('t6'), th.u(2)::uuid)$q$, 'introuvable', 'camion d''un autre refusé');
select public.fret_accept(th.id('m1'), th.id('t1'), th.u(2)::uuid);
select th.expect(2, 'fret:', 'Mission de fret à conduire%/fret/chauffeur', 'chauffeur salarié prévenu'); select th.expect(3, 'fret:', 'Un transporteur a accepté%', 'cliente prévenue');
select th.check_true(th.last(6, 'offre-fret:') is null, 'offre retirée chez les autres');
select th.as_user(th.u(2)); select th.check_true((select net_fcfa is null and i_drive and not i_carry and fleet = 'CargoLine CI' and client_phone is not null from public.fret_jobs()), 'salarié : voit sa mission, sans les montants');
select th.check_true((select count(*) from public.fret_missions) = 0, 'salarié : pas de lecture directe des montants');
select th.expect_error($q$select public.fret_driver_cancel(th.id('m1'))$q$, 'introuvable', 'salarié : ne se désiste pas à la place de la flotte');
select th.as_user(th.u(3)); select th.check_true((select driver = 'Salif' and carrier = 'CargoLine CI' and truck = 'Actros FL 1' and driver_phone is not null and otp is not null and refund_now = price_fcfa - round(price_fcfa * 0.1) from public.fret_shipments()), 'cliente : transporteur, chauffeur, camion, code et remboursement affichés');

-- ===== Place restante, planning, retour chargé =====
select th.keep('m2', th.ask('Abidjan', 'Bouaké', 2, 15000, 40)); select th.keep('m3', th.ask('Abidjan', 'Bouaké', 2, 6000, 5)); select th.keep('m4', th.ask('Bouaké', 'Abidjan', 2, 5000, 10));
select th.keep('m5', th.ask('Bouaké', 'Abidjan', 3, 5000, 10)); select th.keep('m6', th.ask('Korhogo', 'Abidjan', 3, 5000, 10));
select th.as_user(th.u(1)); select public.fret_accept(th.id('m2'), th.id('t1'), th.u(2)::uuid);
select th.check_true((select loads->0->>'left_m3' = '10.0' and loads->0->>'left_kg' = '5000' and loads->0->>'missions' = '2' from public.fret_my_trucks(current_date, current_date) where id = th.id('t1')), 'deux chargements partagent le camion : place restante exacte');
select th.expect_error($q$select public.fret_accept(th.id('m3'), th.id('t1'), th.u(2)::uuid)$q$, 'Charge utile', 'charge utile dépassée');
select th.expect_error($q$select public.fret_accept(th.id('m4'), th.id('t1'), th.u(2)::uuid)$q$, 'déjà engagé', 'retour le jour même impossible');
select th.expect_error($q$select public.fret_accept(th.id('m4'), th.id('t2'), th.u(2)::uuid)$q$, 'Ce chauffeur est déjà engagé', 'un chauffeur ne conduit pas deux camions');
select th.check_true((select back = 'retour' and jsonb_array_length(trucks) = 2 and trucks->0->>'plate' = 'FL 1' from public.fret_open_missions() where id = th.id('m5')), 'retour chargé proposé, camion concerné en premier');
select th.check_true((select id from public.fret_open_missions() limit 1) = th.id('m5'), 'retour chargé en tête de liste');
select th.expect(1, 'offre-fret:' || th.id('m5'), 'Retour chargé possible%', 'notification de retour chargé');
select th.expect_error($q$select public.fret_accept(th.id('m6'), th.id('t1'), th.u(2)::uuid)$q$, 'déjà engagé', 'trop loin pour enchaîner');
select public.fret_accept(th.id('m5'), th.id('t1'), th.u(2)::uuid);
select th.check_true((select jsonb_array_length(loads) from public.fret_my_trucks(current_date, current_date) where id = th.id('t1')) = 2, 'retour chargé pris : deux trajets au planning');
select th.expect_error($q$select public.fret_truck_pause(th.id('t1'), true)$q$, 'missions', 'camion engagé : pas d''immobilisation');
select public.fret_truck_pause(th.id('t2'), true); select th.expect_error($q$select public.fret_accept(th.id('m3'), th.id('t2'), th.u(2)::uuid)$q$, 'immobilisé', 'camion immobilisé refusé'); select public.fret_truck_pause(th.id('t2'), false);
select th.expect_error($q$select public.fret_driver_end(th.u(1)::uuid, th.u(2)::uuid)$q$, 'missions', 'chauffeur engagé : pas de départ de la flotte');
select public.fret_driver_invite('fre7@test.ci'); select th.as_user(th.u(7)); select public.fret_driver_answer(th.u(1)::uuid, true);
select th.as_user(th.u(1)); select th.expect_error($q$select public.fret_assign(th.id('m1'), th.id('t1'), th.u(7)::uuid)$q$, 'autre chauffeur', 'même trajet, même camion : un seul chauffeur');
select public.fret_assign(th.id('m5'), th.id('t2'), th.u(7)::uuid);
select th.expect(7, 'fret:', 'Mission de fret à conduire%', 'nouveau chauffeur prévenu'); select th.expect(2, 'fret:' || th.id('m5'), 'Mission confiée%', 'ancien chauffeur prévenu');
select public.fret_assign(th.id('m5'), th.id('t1'), th.u(2)::uuid);

-- ===== Enlèvement et livraison =====
select th.as_user(th.u(7)); select th.expect_error($q$select public.fret_start(th.id('m1'), 10000)$q$, 'introuvable', 'un autre chauffeur ne démarre pas');
select th.as_user(th.u(2)); select th.expect_error($q$select public.fret_start(th.id('m1'), 10000)$q$, 'Trop tôt', 'pas d''enlèvement deux jours avant');
reset role; select th.move('m1', 0); select th.move('m2', 0); select th.move('m5', 1); set role authenticated;
select th.as_user(th.u(2)); select th.expect_error($q$select public.fret_start(th.id('m1'), 12000)$q$, '15 %', 'poids trop supérieur au déclaré');
select public.fret_start(th.id('m1'), 11000); select public.fret_start(th.id('m2'), 16000);
select th.expect_error($q$select public.fret_start(th.id('m5'), 5000)$q$, 'encore en route', 'pas de nouveau départ avant la fin de la tournée');
select th.expect_error($q$select public.fret_deliver(th.id('m1'), '000000x')$q$, 'incorrect', 'mauvais code refusé');
reset role; select set_config('th.o1', th.otp('m1'), false); set role authenticated; select th.as_user(th.u(2));
select th.check_true(public.fret_deliver(th.id('m1'), current_setting('th.o1')) is null, 'livraison par le salarié : aucun montant affiché');
select th.check_true(th.bal(2) = 0 and th.bal(1) = (th.m('m1')).price_fcfa - round((th.m('m1')).price_fcfa * 0.08), 'la flotte est payée, pas le salarié');
select th.expect(3, 'fret:' || th.id('m1'), 'Marchandise livrée%', 'cliente prévenue de la livraison'); select th.expect(1, 'fret:' || th.id('m1'), 'Mission livrée%', 'patron prévenu de la livraison');

-- ===== Notes =====
select th.as_user(th.u(5)); select th.expect_error($q$select public.fret_rate(th.id('m1'), 5)$q$, 'introuvable', 'un tiers ne note pas');
select th.as_user(th.u(3)); select th.expect_error($q$select public.fret_rate(th.id('m2'), 5)$q$, 'livrée', 'pas de note avant la livraison');
select th.expect_error($q$select public.fret_rate(th.id('m1'), 6)$q$, '1 à 5', 'note invalide'); select public.fret_rate(th.id('m1'), 4, 'Ponctuel');
select th.expect_error($q$select public.fret_rate(th.id('m1'), 1)$q$, 'déjà notée', 'une seule note');
select th.as_user(th.u(2)); select public.fret_rate(th.id('m1'), 5);
select th.as_user(th.u(1)); select th.expect_error($q$select public.fret_rate(th.id('m1'), 1)$q$, 'déjà notée', 'transporteur : une seule note par mission');
select th.check_true((select stars = 4 and ratings = 1 and comments->0->>'comment' = 'Ponctuel' from public.fret_my_stars()), 'note du transporteur');
select th.check_true((select stars = 4 and delivered = 1 and upcoming = 2 from public.fret_fleet_people(current_date - 1, current_date) where driver_id = th.u(2)::uuid), 'chiffres du chauffeur');

-- ===== Offres =====
select th.as_user(th.u(3)); update avant set r = th.bal(3); select th.keep('o1', th.ask('Abidjan', 'San Pédro', 10, 8000, 30, true));
select th.check_true(not (th.m('o1')).paid and th.bal(3) = (select r from avant), 'demande d''offres : rien n''est débité'); select th.expect(6, 'offre-fret:' || th.id('o1'), 'Demande de prix%', 'transporteurs prévenus');
select th.as_user(th.u(6)); select th.expect_error($q$select public.fret_accept(th.id('o1'), th.id('t6'))$q$, 'compare des offres', 'pas d''acceptation directe en mode offres');
select set_config('th.q', (th.m('o1')).quote_fcfa::text, false);
select th.expect_error($q$select public.fret_offer(th.id('o1'), th.id('t6'), null, 1000)$q$, 'Prix entre', 'prix trop bas');
select th.expect_error($q$select public.fret_offer(th.id('o1'), th.id('t6'), null, current_setting('th.q')::int * 2)$q$, 'Prix entre', 'prix trop haut');
select th.expect_error($q$select public.fret_offer(th.id('o1'), th.id('t6'), null, current_setting('th.q')::int, 'Appelez le 07 07 07 07 07')$q$, 'Pas de numéro', 'pas de contact dans l''offre');
select public.fret_offer(th.id('o1'), th.id('t6'), null, current_setting('th.q')::int, 'Camion bâché'); select public.fret_offer(th.id('o1'), th.id('t6'), null, current_setting('th.q')::int - 5000, 'Camion bâché');
select th.check_true((select my_price = current_setting('th.q')::int - 5000 from public.fret_open_missions() where id = th.id('o1')), 'offre modifiable');
select th.as_user(th.u(1)); select public.fret_offer(th.id('o1'), th.id('t2'), th.u(7)::uuid, current_setting('th.q')::int + 5000);
select th.as_user(th.u(5)); select th.check_true((select count(*) from public.fret_offer_list(th.id('o1'))) = 0, 'offres invisibles pour un tiers');
select th.expect_error($q$select public.fret_choose(th.offer('o1', current_setting('th.q')::int - 5000))$q$, 'introuvable', 'un tiers ne choisit pas');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 2 and min(price_fcfa) = current_setting('th.q')::int - 5000 and bool_or(fleet and stars = 4 and delivered = 1 and carrier = 'CargoLine CI') from public.fret_offer_list(th.id('o1'))), 'offres comparables : prix, note, livraisons');
select th.expect(3, 'offres:', 'Offre reçue%', 'cliente prévenue de l''offre');
select public.fret_choose(th.offer('o1', current_setting('th.q')::int - 5000));
select th.check_true(th.bal(3) = (select r from avant) - current_setting('th.q')::int + 5000 and (th.m('o1')).status = 'acceptee' and (th.m('o1')).paid, 'offre choisie : prix de l''offre débité');
select th.expect(6, 'fret:' || th.id('o1'), 'Votre offre est choisie%', 'transporteur choisi prévenu'); select th.expect(1, 'offre-fret:' || th.id('o1'), 'Offre non retenue%', 'autre transporteur prévenu');
select th.expect_error($q$select public.fret_choose(th.offer('o1', current_setting('th.q')::int + 5000))$q$, 'plus valable', 'pas de second choix');
select th.as_user(th.u(6)); select public.fret_driver_cancel(th.id('o1'));
select th.check_true(th.bal(3) = (select r from avant) and not (th.m('o1')).paid and (th.m('o1')).price_fcfa = current_setting('th.q')::int, 'désistement : cliente remboursée');
select th.expect(3, 'fret:' || th.id('o1'), 'Le transporteur s''est désisté%autre offre%', 'cliente invitée à choisir une autre offre');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 1 from public.fret_offer_list(th.id('o1'))), 'l''autre offre redevient disponible');
select th.as_user(th.u(1)); select public.fret_truck_pause(th.id('t2'), true);
select th.as_user(th.u(3)); select th.expect_error($q$select public.fret_choose(th.offer('o1', current_setting('th.q')::int + 5000))$q$, 'plus disponible', 'offre d''un camion immobilisé refusée');
select th.as_user(th.u(1)); select public.fret_truck_pause(th.id('t2'), false);
select th.as_user(th.u(3)); select public.fret_choose(th.offer('o1', current_setting('th.q')::int + 5000)); select th.check_true((th.m('o1')).driver_id = th.u(7)::uuid, 'seconde offre choisie avec son chauffeur');
select th.keep('o2', th.ask('Abidjan', 'Korhogo', 5, 8000, 30, true));
select th.as_user(th.u(6)); select public.fret_offer(th.id('o2'), th.id('t6'), null, (th.m('o2')).quote_fcfa); select public.fret_offer_withdraw(th.id('o2')); select th.expect_error($q$select public.fret_offer_withdraw(th.id('o2'))$q$, 'introuvable', 'offre retirée une seule fois');
select th.as_user(th.u(3)); update avant set r = th.bal(3); select th.check_true(public.fret_cancel(th.id('o2')) = 0, 'annuler une demande non payée ne rembourse rien'); select th.check_true(th.bal(3) = (select r from avant), 'solde inchangé');

-- ===== Entreprise =====
select th.expect_error($q$select public.fret_company_invite('fre4@test.ci', 1000)$q$, 'Enregistrez', 'entreprise à créer d''abord');
select public.fret_company_save('Rizerie du Sud', 'CI-ABJ-1'); select public.fret_company_invite('fre4@test.ci', 200000); select th.keep('c', (select id from public.fret_my_companies()));
select th.as_user(th.u(4)); select th.expect_error($q$select th.ask('Abidjan', 'Bouaké', 20, 1000, 5, false, th.id('c'))$q$, 'ne faites pas partie', 'invitation non acceptée : pas d''expédition');
select public.fret_company_answer(th.id('c'), true); select th.expect(3, 'membre:', 'Invitation acceptée%', 'responsable prévenue');
select th.as_user(th.u(5)); select th.expect_error($q$select th.ask('Abidjan', 'Bouaké', 20, 1000, 5, false, th.id('c'))$q$, 'ne faites pas partie', 'un tiers n''utilise pas l''entreprise');
update avant set r = th.bal(3); select th.as_user(th.u(4)); select th.keep('e1', th.ask('Abidjan', 'Bouaké', 20, 1000, 5, false, th.id('c')));
select th.check_true(th.bal(4) = 0 and th.bal(3) = (select r from avant) - (th.m('e1')).price_fcfa, 'le Wallet de l''entreprise paie');
select th.check_true((select spent_fcfa = (th.m('e1')).price_fcfa and cap_fcfa = 200000 from public.fret_my_companies()), 'dépense du mois suivie');
select th.expect_error($q$select th.ask('Abidjan', 'Bouaké', 20, 25000, 5, false, th.id('c'))$q$, 'Plafond mensuel', 'plafond mensuel respecté');
select th.keep('e2', th.ask('Abidjan', 'Korhogo', 20, 25000, 30, true, th.id('c')));
select th.as_user(th.u(6)); select public.fret_offer(th.id('e2'), th.id('t6'), null, (th.m('e2')).quote_fcfa);
select th.as_user(th.u(4)); select th.expect_error($q$select public.fret_choose(th.offer('e2', (th.m('e2')).quote_fcfa))$q$, 'Plafond mensuel', 'plafond aussi au choix d''une offre');
select th.as_user(th.u(3)); select th.check_true((select by_name = 'Colin Collegue' and company = 'Rizerie du Sud' from public.fret_shipments() where id = th.id('e1')), 'responsable : voit les expéditions de l''équipe');
select public.fret_company_cap(th.u(4)::uuid, 9000000); select public.fret_choose(th.offer('e2', (th.m('e2')).quote_fcfa));
select th.check_true((select count(*) = 2 and sum(cost_fcfa) = (th.m('e1')).price_fcfa + (th.m('e2')).price_fcfa from public.fret_company_rows(current_date - 1, current_date)), 'relevé de l''entreprise exact');
select th.as_user(th.u(4)); select th.check_true((select count(*) from public.fret_company_rows(current_date - 1, current_date)) = 0, 'relevé réservé au responsable');
update avant set r = th.bal(3); select th.check_true(public.fret_cancel(th.id('e1')) = (th.m('e1')).price_fcfa, 'collaborateur : annule sa propre expédition');
select th.check_true(th.bal(4) = 0 and th.bal(3) = (select r from avant) + (th.m('e1')).price_fcfa, 'annulation : c''est l''entreprise qui est remboursée');
select th.as_user(th.u(3)); select public.fret_company_remove(th.id('c'), th.u(4)::uuid);
select th.as_user(th.u(4)); select th.expect_error($q$select th.ask('Abidjan', 'Bouaké', 20, 1000, 5, false, th.id('c'))$q$, 'ne faites pas partie', 'collaborateur retiré : plus d''accès');

-- ===== Transporteur absent =====
select th.as_user(th.u(3)); select th.keep(k, th.ask('Yamoussoukro', 'Bouaké', 40, 2000, 5)) from unnest(array['a1', 'a2', 'a3']) k;
select th.as_user(th.u(6)); select public.fret_accept(th.id(k), th.id('t6')) from unnest(array['a1', 'a2', 'a3']) k;
reset role; select th.move('a1', -1); select th.move('a2', -3); select th.move('a3', 0); set role authenticated;
select th.as_user(th.u(3)); update avant set r = th.bal(3); select public.fret_sweep();
select th.check_true(th.bal(3) = (select r from avant) + (th.m('a2')).price_fcfa and (th.m('a2')).end_reason = 'manquee', 'jamais enlevée : remboursement automatique');
select th.expect(6, 'fret:' || th.id('a2'), 'Mission perdue%', 'transporteur absent prévenu'); select th.expect(3, 'fret:' || th.id('a2'), 'Marchandise jamais enlevée%', 'cliente prévenue du remboursement');
select th.check_true((select late and refund_now = price_fcfa from public.fret_shipments() where id = th.id('a1')), 'date manquée : annulation gratuite annoncée');
select th.check_true(public.fret_cancel(th.id('a1')) = (th.m('a1')).price_fcfa, 'date manquée : annulation sans frais');

-- ===== Photos =====
reset role; insert into storage.objects (bucket_id, name) values ('fret', th.id('m2') || '/11111111-1111-1111-1111-111111111111.jpg'); set role authenticated;
select th.as_user(th.u(5)); select th.check_true(not public.fret_can_photo(th.id('m2') || '/22222222-1111-1111-1111-111111111111.jpg') and (select count(*) from storage.objects where bucket_id = 'fret') = 0, 'photos : tiers exclu');
select th.expect_error($q$select public.fret_photo_add(th.id('m2'), 'x')$q$, 'introuvable', 'photo : tiers refusé');
select th.as_user(th.u(2)); select th.check_true(public.fret_can_photo(th.id('m2') || '/22222222-1111-1111-1111-111111111111.jpg') and not public.fret_can_photo('x/../y.jpg'), 'photos : chauffeur autorisé, nom contrôlé');
select public.fret_photo_add(th.id('m2'), th.id('m2') || '/11111111-1111-1111-1111-111111111111.jpg');
select th.as_user(th.u(3)); select th.check_true((select place = 'en_cours' from public.fret_photo_list(th.id('m2'))), 'cliente : voit la photo et son étape');

-- ===== Litiges =====
select th.expect_error($q$select public.fret_claim(th.id('o1'), 'absent', 'Personne n''est venu')$q$, 'jour de l''enlèvement', 'pas de litige avant la date');
select th.expect_error($q$select public.fret_claim(th.id('m2'), 'dommage', 'court')$q$, '10 à', 'description obligatoire');
select public.fret_claim(th.id('m2'), 'dommage', 'Sacs mouillés à l''arrivée'); select th.expect_error($q$select public.fret_claim(th.id('m2'), 'retard', 'Encore un problème')$q$, 'déjà un litige', 'un litige ouvert à la fois');
select th.expect(9, 'litige-fret:', 'Litige Fret%/admin/fret', 'équipe prévenue du litige'); select th.expect(1, 'litige-fret:', 'Un litige est ouvert%/fret/flotte', 'transporteur prévenu du litige');
select th.as_user(th.u(5)); select th.expect_error($q$select public.fret_claim(th.id('m2'), 'dommage', 'Je ne suis pas concerné')$q$, 'introuvable', 'litige : tiers refusé');
select th.expect_error($q$select * from public.fret_claims_open()$q$, 'Réservé', 'liste des litiges : équipe seulement'); select th.check_true((select count(*) from public.fret_claims) = 0, 'litiges illisibles pour un tiers');
reset role; select set_config('th.o2', th.otp('m2'), false); set role authenticated;
select th.as_user(th.u(1)); update avant set r = th.bal(1); select th.check_true(public.fret_deliver(th.id('m2'), current_setting('th.o2')) = 0, 'livrée avec litige : rien n''est versé');
select th.check_true(th.bal(1) = (select r from avant) and (th.m('m2')).held, 'livrée avec litige : argent gardé');
select th.as_user(th.u(9)); select th.check_true((select client = 'Claire Cliente' and carrier = 'CargoLine CI' and driver = 'Salif Salarie' and refund_max = price_fcfa and held from public.fret_claims_open()), 'équipe : dossier complet');
select th.expect_error($q$select public.fret_claim_decide(th.claim('m2'), true, 99999999, false, false, 'ok')$q$, 'Remboursement de', 'remboursement plafonné');
select th.expect_error($q$select public.fret_claim_decide(th.claim('m2'), false, 5000, false, false, 'non')$q$, 'suppose', 'pas de remboursement en rejetant');
select th.as_user(th.u(1)); select th.expect_error($q$select public.fret_claim_decide(th.claim('m2'), true, 0, false, false, 'moi')$q$, 'Réservé', 'le transporteur ne décide pas');
select th.as_user(th.u(9)); select public.fret_claim_decide(th.claim('m2'), true, 50000, true, false, 'Un sac sur dix abîmé');
select th.check_true(th.bal(1) = (select r from avant) + (th.m('m2')).price_fcfa - 50000 - round(((th.m('m2')).price_fcfa - 50000) * 0.08) and not (th.m('m2')).held and (th.m('m2')).refunded_fcfa = 50000, 'litige tranché : solde versé au transporteur');
select th.expect(3, 'litige-fret:', 'Litige tranché : 50 000 FCFA%', 'cliente prévenue de la décision');
select th.as_user(th.u(3)); select public.fret_claim(th.id('m1'), 'perte', 'Deux sacs manquants');
select th.as_user(th.u(9)); update avant set r = th.bal(1); select public.fret_claim_decide(th.claim('m1'), true, 20000, true, false, 'Sacs manquants confirmés'); select th.check_true(th.bal(1) = (select r from avant) - 20000 and (th.m('m1')).refunded_fcfa = 20000, 'déjà payé : reprise au transporteur');
select th.as_user(th.u(6)); select public.fret_claim(th.id('a3'), 'absent', 'Client absent, entrepôt fermé'); select th.as_user(th.u(3)); select th.expect_error($q$select public.fret_cancel(th.id('a3'))$q$, 'litige est ouvert', 'pas d''annulation pendant un litige');
select th.as_user(th.u(9)); select th.expect_error($q$select public.fret_claim_decide(th.claim('a3'), true, 1000, false, false, 'x')$q$, 'Clore', 'mission en cours : remboursement seulement en la closant');
update avant set r = th.bal(6); select public.fret_claim_decide(th.claim('a3'), true, (th.m('a3')).price_fcfa - 10000, false, true, 'Client absent'); select th.check_true(th.bal(6) = (select r from avant) + 9200 and (th.m('a3')).status = 'annulee', 'client absent : transporteur dédommagé, mission close');
select th.as_user(th.u(2)); select public.fret_start(th.id('m5'), 5000); select public.fret_claim(th.id('m5'), 'refus', 'Le destinataire refuse la livraison');
select th.as_user(th.u(9)); select public.fret_claim_decide(th.claim('m5'), false, 0, false, false, 'Le destinataire accepte finalement'); select th.check_true((th.m('m5')).status = 'en_cours', 'litige rejeté : la mission continue');

-- ===== Papiers, relevés, sécurité, comptes =====
reset role; update public.documents set expires_on = current_date - 1 where subject_ref = th.id('t6')::text and label = 'Assurance'; set role authenticated;
select th.as_user(th.u(3)); select th.keep('z', th.ask('Abidjan', 'Bouaké', 60, 1000, 5)); select th.keep('y', th.ask('Abidjan', 'Bouaké', 60, 1000, 5));
select th.as_user(th.u(6)); select th.expect_error($q$select public.fret_accept(th.id('z'), th.id('t6'))$q$, 'expiré', 'assurance expirée : pas de nouvelle mission');
reset role; update public.documents set replaced_at = now() where subject_ref = th.id('t6')::text and label = 'Assurance';
insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review) values (th.u(6)::uuid, 'vehicule', th.id('t6')::text, 'Assurance', 'n6', 'application/pdf', 1, current_date + 300, 'a_verifier'); set role authenticated;
select th.as_user(th.u(6)); select public.fret_accept(th.id('z'), th.id('t6')); select th.check_true((th.m('z')).status = 'acceptee', 'document renouvelé en vérification : le travail continue');
reset role; insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review) values (th.u(7)::uuid, 'role', 'chauffeur_fret_salarie', 'Permis C', 'p7', 'application/pdf', 1, current_date - 1, 'accepte'); set role authenticated;
select th.as_user(th.u(1)); select th.expect_error($q$select public.fret_accept(th.id('y'), th.id('t2'), th.u(7)::uuid)$q$, 'Permis C', 'permis du salarié expiré : refusé');
select th.check_true((select problem like '%Permis C%' from public.fret_fleet_people(current_date, current_date) where driver_id = th.u(7)::uuid), 'patron averti du permis expiré');
select th.check_true((select sum(net_fcfa) = (select sum(net_fcfa) from public.fret_my_trucks(current_date - 1, current_date)) and count(*) = 2 from public.fret_carrier_rows(current_date - 1, current_date)), 'relevé du transporteur = chiffres des camions');
select th.as_user(th.u(5)); select th.expect_error(format('select * from public.%I', t), 'permission denied', 'table fermée : ' || t) from unnest(array['fret_offers', 'fret_drivers', 'fret_companies', 'fret_company_members', 'fret_photos', 'fret_ratings', 'fret_drops', 'fret_fleets']) t;
select th.expect_error('select public.' || f, 'permission denied', 'fonction interne fermée : ' || f) from unnest(array['fret_settle(null, 0, ''livree'', '''')', 'fret_take(null, null, null, null)', 'fret_charge(null, null, 1, '''')']) f;
reset role;
select th.check_true((select array_agg(distinct proname::text order by proname::text) from pg_proc where pronamespace = 'public'::regnamespace and proname !~ '^gen_' and has_function_privilege('anon', oid, 'execute')) @> array['colis_track', 'fret_track', 'sec_shared'] and not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname like 'fret\_%' and proname <> 'fret_track' and has_function_privilege('anon', oid, 'execute')), 'visiteurs : seul le suivi est ouvert');
select th.check_true(not exists (select 1 from public.fret_missions where shipper_id::text like '%181_' and paid and status in ('livree', 'annulee') and not held and driver_net_fcfa + commission_fcfa + refunded_fcfa <> price_fcfa), 'chaque mission close : client + transporteur + Transvia = prix payé');
select th.check_true(not exists (select 1 from public.wallets w where w.balance_fcfa <> (select coalesce(sum(e.amount_fcfa), 0) from public.wallet_entries e where e.profile_id = w.profile_id)), 'cohérence globale : chaque solde = somme de son journal');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 18 PASSENT ==='; end $$;
