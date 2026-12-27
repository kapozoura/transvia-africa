-- Tests réels du Lot 19 (Pilotage).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000191' || n::text $$;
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
create temp table avant as select 0::bigint r, 0::bigint s; grant all on avant to authenticated;
-- 1 fondateur, 2 finance, 3 croissance, 4 admin, 5 client, 6 chauffeur VTC, 7 client bis (même téléphone)
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'pil' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', tel)
from (values (1,'Fanta Fondatrice','+2250771000001'),(2,'Fiona Finance','+2250771000002'),(3,'Cyr Croissance','+2250771000003'),(4,'Ada Admin','+2250771000004'),(5,'Clément Client','+2250771000005'),(6,'Vic Vtc','+2250771000006'),(7,'Clone Client','0771000005')) x(n, nm, tel);
update public.profiles set staff_role = 'fondateur' where id = th.u(1)::uuid;

-- ===== La comptabilité de tous les services des lots précédents tombe juste =====
-- Le lot 12 a inséré à la main de fausses opérations « -N1 », jamais payées : elles sont comptées à part.
create temp table faux as select coalesce(sum(o.held + o.margin), 0)::bigint t from public.fin_ops o where o.id in (select id from public.fret_missions where ref like '%-N1' union all select id from public.colis_parcels where ref like '%-N1' union all select id from public.bus_bookings where ref like '%-N1' union all select id from public.rental_bookings where ref like '%-N1');
grant select on faux to authenticated;
select th.check_true((select count(distinct service) = 7 from public.fin_ops), 'les 7 services sont dans la comptabilité');
select th.check_true((select count(*) from public.fin_ops) = (select count(*) from public.carpool_bookings) + (select count(*) from public.bus_bookings) + (select count(*) from public.vtc_rides) + (select count(*) from public.colis_parcels)
  + (select count(*) from public.fret_missions where paid) + (select count(*) from public.rental_bookings) + (select count(*) from public.tp_passes), 'aucune opération oubliée ni comptée deux fois');
set role authenticated; select th.as_user(th.u(1));
select th.check_true((select gap_fcfa + (select t from faux) = 0 from public.fin_overview()), 'écart comptable nul sur les 7 services');
select th.check_true((select entries_gap_fcfa = 0 from public.fin_overview()), 'Wallets = journal');
select th.check_true((select result_fcfa = margin_fcfa - team_paid_fcfa from public.fin_overview()), 'résultat = marge - versements de l''équipe');
select th.check_true(public.fin_budget_left() = 0, 'anciens ajustements repris : budget à zéro');

-- ===== Accès =====
select th.expect_error($q$select public.team_set('pil9@test.ci', 'admin')$q$, 'Aucun compte', 'accès : compte inconnu');
select th.expect_error($q$select public.team_set('pil1@test.ci', null)$q$, 'votre propre accès', 'le fondateur ne se retire pas');
select th.expect_error($q$select public.team_set('pil2@test.ci', 'roi')$q$, 'inconnu', 'accès inventé refusé');
select public.team_set('PIL2@test.ci', 'finance'); select public.team_set('pil3@test.ci', 'croissance'); select public.team_set('pil4@test.ci', 'admin');
select th.expect_error($q$select public.team_set('pil4@test.ci', 'admin')$q$, 'déjà', 'même accès deux fois');
select th.expect(2, 'equipe', 'Accès équipe Transvia : Finance%/admin/pilotage', 'nouveau membre prévenu');
select th.check_true((select count(*) >= 4 and (array_agg(staff_role))[1] = 'fondateur' from public.team_list()), 'liste de l''équipe');
select th.as_user(th.u(4));
select th.check_true(public.is_staff() and public.pil_role() = 'admin', 'admin : équipe');
select th.expect_error($q$select public.team_set('pil5@test.ci', 'admin')$q$, 'Fondateur', 'admin : ne donne pas d''accès');
select th.expect_error($q$select * from public.team_list()$q$, 'Fondateur', 'admin : pas d''espace Fondateur');
select th.expect_error($q$select * from public.fin_overview()$q$, 'Finance', 'admin : pas de Finance');
select th.expect_error($q$select * from public.fin_journal(current_date, current_date)$q$, 'Finance', 'admin : pas de journal');
select th.expect_error($q$select public.fin_fund(1000, 'pour moi')$q$, 'Finance', 'admin : ne dote pas son budget');
select th.check_true((select count(*) from public.wallets where profile_id <> th.u(4)::uuid) = 0 and (select count(*) from public.wallet_entries) = 0, 'admin : ne lit pas les Wallets des autres');
select th.check_true((select count(*) from public.pil_services(current_date - 30, current_date)) = 7, 'admin : tableaux de bord');
select th.check_true((select count(*) from public.profiles) > 10, 'admin : dossiers toujours lisibles');
select th.as_user(th.u(2));
select th.check_true(not public.is_staff() and (select count(*) from public.profiles) = 1 and (select count(*) from public.admin_log) = 0, 'finance : chiffres seulement, pas les dossiers');
select th.check_true((select count(*) from public.pil_services(current_date - 30, current_date)) = 7, 'finance : tableaux de bord');
select th.expect_error($q$select public.fin_pay('pil5@test.ci', 1000, 'essai')$q$, 'Réservé', 'finance : dote mais ne paie pas');
select th.expect_error($q$select * from public.pil_alerts()$q$, 'Réservé', 'finance : pas d''alertes nominatives');
select th.expect_error($q$select public.team_send('tous', null, 'Titre', 'Message')$q$, 'Réservé', 'finance : pas de message à tous');
select th.as_user(th.u(3));
select th.check_true((select count(*) from public.pil_people(current_date - 30, current_date)) = 1, 'croissance : tableaux de bord');
select th.expect_error($q$select * from public.fin_overview()$q$, 'Finance', 'croissance : pas de Finance');
select th.expect_error($q$select * from public.fin_moves_list()$q$, 'Réservé', 'croissance : pas les versements');
select th.as_user(th.u(5));
select th.expect_error('select * from public.' || f, 'Réservé', 'client : ' || f) from unnest(array['pil_services(current_date, current_date)', 'pil_days(current_date, current_date)', 'pil_routes(current_date, current_date)', 'pil_people(current_date, current_date)',
  'pil_alerts()', 'fin_overview()', 'fin_flows(current_date, current_date)', 'fin_journal(current_date, current_date)', 'fin_top_wallets()', 'fin_moves_list()', 'fin_budget_left()', 'team_list()', 'team_messages_list()',
  $f$team_set('pil5@test.ci', 'admin')$f$, $f$fin_fund(1000, 'abc')$f$, $f$fin_pay('pil5@test.ci', 1, 'abc')$f$, $f$wallet_adjust(null, 1, 'abc')$f$]) f;
select th.expect_error('select * from public.' || t, 'permission denied', 'fermé : ' || t) from unnest(array['fin_ops', 'fin_moves', 'team_messages', 'fin_budget()', $f$pil_check(array['admin'])$f$]) t;
select th.expect_error($q$update public.profiles set staff_role = 'fondateur' where id = auth.uid()$q$, 'permission denied', 'personne ne se donne un accès');
set role anon; select th.as_user(null);
select th.expect_error('select * from public.' || t, 'permission denied', 'visiteur : ' || t) from unnest(array['fin_ops', 'fin_overview()', 'pil_services(current_date, current_date)', 'team_list()']) t;
set role authenticated;

-- ===== Budget et versements =====
select th.as_user(th.u(4)); select th.expect_error($q$select public.fin_pay('pil5@test.ci', 1000, 'geste')$q$, 'Budget insuffisant', 'pas de versement sans budget');
select th.as_user(th.u(2));
select th.expect_error($q$select public.fin_fund(0, 'rien')$q$, 'Montant', 'dotation nulle'); select th.expect_error($q$select public.fin_fund(1000, '')$q$, 'Motif', 'dotation sans motif');
select th.check_true(public.fin_fund(50000, 'Budget décembre') = 50000, 'dotation'); select th.expect_error($q$select public.fin_fund(-60000, 'reprise')$q$, 'Reprise impossible', 'reprise supérieure au budget');
select th.as_user(th.u(4));
select th.expect_error($q$select public.fin_pay('pil4@test.ci', 1000, 'pour moi')$q$, 'vous-même', 'on ne se paie pas soi-même');
select th.expect_error($q$select public.fin_pay('pil5@test.ci', 1000, ' ')$q$, 'Motif', 'versement sans motif');
select th.expect_error($q$select public.fin_pay('pil5@test.ci', 50001, 'trop')$q$, 'Budget insuffisant', 'versement supérieur au budget');
select th.expect_error($q$select public.fin_pay('x@test.ci', 10, 'abc')$q$, 'Aucun compte', 'versement : compte inconnu');
select th.check_true(public.fin_pay('PIL5@test.ci', 30000, 'Geste commercial') = 'Clément Client', 'versement fait');
select th.check_true(th.bal(5) = 30000 and public.fin_budget_left() = 20000, 'versement : Wallet crédité, budget diminué');
select th.expect(5, 'versement:', 'Transvia vous a versé 30 000 FCFA%Geste commercial%/wallet', 'bénéficiaire prévenu');
select th.expect_error($q$select public.fin_pay('pil5@test.ci', -40000, 'erreur')$q$, 'inférieur', 'reprise supérieure au solde');
select public.fin_pay('pil5@test.ci', -5000, 'Erreur de montant'); select th.check_true(th.bal(5) = 25000 and public.fin_budget_left() = 25000, 'reprise : revient au budget');
select th.check_true((select budget_after = 25000 and author = 'Ada Admin' and email = 'pil5@test.ci' from public.fin_moves_list(1)), 'journal des versements');
reset role; select th.expect_error($q$update public.fin_moves set reason = 'x'$q$, 'inaltérable', 'journal du budget inaltérable'); set role authenticated;
select th.as_user(th.u(1)); select th.check_true((select gap_fcfa + (select t from faux) = 0 and team_paid_fcfa >= 25000 from public.fin_overview()), 'écart toujours nul après versements');

-- ===== Chiffres exacts d'une course, le jour même =====
reset role; insert into public.profile_roles (profile_id, role, status) values (th.u(6)::uuid, 'chauffeur_vtc', 'actif'); set role authenticated; select th.as_user(th.u(1));
create temp table s0 as select * from public.pil_services(current_date, current_date) where service = 'vtc'; create temp table h0 as select * from public.fin_overview(); create temp table p0 as select * from public.pil_people(current_date, current_date);
select th.as_user(th.u(5)); select public.vtc_book('Plateau', 'Cocody', 'eco');
select th.as_user(th.u(1));
select th.check_true((select n.orders = s0.orders + 1 and n.running = s0.running + 1 and n.margin_fcfa = s0.margin_fcfa from public.pil_services(current_date, current_date) n, s0 where n.service = 'vtc'), 'course payée : comptée, pas encore de marge');
select th.check_true((select n.held_fcfa - h0.held_fcfa = h0.wallets_fcfa - n.wallets_fcfa and n.held_fcfa > h0.held_fcfa and n.gap_fcfa = h0.gap_fcfa from public.fin_overview() n, h0), 'argent gardé = argent sorti du Wallet');
select th.check_true((select n.buyers = p0.buyers + 1 from public.pil_people(current_date, current_date) n, p0), 'nouveau client compté');
reset role; select th.keep('r', (select id from public.vtc_rides where passenger_id = th.u(5)::uuid)); update public.vtc_rides set driver_id = th.u(6)::uuid, status = 'en_cours' where id = th.id('r'); select public.vtc_settle(th.id('r'), 0, 'terminee');
create temp table ride as select commission_fcfa c, price_fcfa p from public.vtc_rides where id = th.id('r'); grant select on ride to authenticated; set role authenticated; select th.as_user(th.u(1));
select th.check_true((select n.done = s0.done + 1 and n.margin_fcfa = s0.margin_fcfa + ride.c and n.volume_fcfa = s0.volume_fcfa + ride.p from public.pil_services(current_date, current_date) n, s0, ride where n.service = 'vtc'), 'course finie : marge = commission');
select th.check_true((select n.gap_fcfa = h0.gap_fcfa and n.held_fcfa = h0.held_fcfa from public.fin_overview() n, h0), 'plus rien de gardé, écart inchangé');
select th.check_true((select sum(volume_fcfa) from public.pil_days(current_date - 5, current_date)) = (select sum(volume_fcfa) from public.pil_services(current_date - 5, current_date))
  and (select sum(margin_fcfa) from public.pil_days(current_date - 5, current_date)) = (select sum(margin_fcfa) from public.pil_services(current_date - 5, current_date)), 'graphique par jour = total des services');
select th.check_true((select count(*) from public.pil_days(current_date - 5, current_date)) = 6, 'un point par jour, même vide');
select th.check_true((select bool_and(service = 'vtc') and bool_or(route = 'Plateau → Cocody') from public.pil_routes(current_date, current_date, 'vtc')), 'trajets par service');
select th.expect_error($q$select * from public.pil_days(current_date, current_date - 1)$q$, 'Période', 'période à l''envers'); select th.expect_error($q$select * from public.pil_days(current_date - 500, current_date)$q$, 'Période', 'période trop longue');

-- ===== Journal =====
select th.as_user(th.u(2));
select th.check_true((select count(*) = 3 from public.fin_journal(current_date, current_date, null, 'pil5@test.ci')), 'journal : recherche par personne');
reset role; select th.check_true((select sum(amount_fcfa) from public.wallet_entries where profile_id = th.u(5)::uuid) = th.bal(5), 'total du journal = solde'); set role authenticated;
select th.check_true((select bool_and(author = 'Ada Admin') and count(*) = 2 from public.fin_journal(current_date, current_date, 'ajustement_equipe', 'pil5@test.ci')), 'journal : auteur des versements');
select th.check_true((select count(*) = 1 from public.fin_journal(current_date - 5, current_date, null, null, 0, 1)), 'journal par pages');
select th.check_true((select sum(entries) from public.fin_flows(current_date, current_date)) > 100 and (select count(*) from public.fin_top_wallets()) = 10, 'flux et plus gros Wallets');

-- ===== Alertes =====
select th.as_user(th.u(4)); select th.check_true((select count(*) = 2 from public.pil_alerts() where kind = 'telephone' and email in ('pil5@test.ci', 'pil7@test.ci')), 'même téléphone sur deux comptes, avec ou sans indicatif');
reset role; select public.wallet_post(th.u(7)::uuid, 1000, 'recharge_simulee', 'x', null) from generate_series(1, 5); set role authenticated;
select th.as_user(th.u(4)); select th.check_true((select detail like '5 recharges%5 000 FCFA' from public.pil_alerts() where kind = 'recharges' and email = 'pil7@test.ci'), 'recharges répétées signalées');

-- ===== Messages =====
select th.expect_error($q$select public.team_send('tous', null, 'T', 'Message')$q$, 'Titre', 'titre trop court'); select th.expect_error($q$select public.team_send('tous', null, 'Titre', repeat('x', 301))$q$, '300', 'message trop long');
select th.expect_error($q$select public.team_send('role', 'roi', 'Titre', 'Message')$q$, 'rôle', 'rôle inconnu'); select th.expect_error($q$select public.team_send('personne', 'x@test.ci', 'Titre', 'Message')$q$, 'Aucun compte', 'personne inconnue');
select th.check_true(public.team_send('personne', 'pil5@test.ci', 'Bonjour', 'Votre dossier est complet') = 1, 'message à une personne'); select th.expect(5, 'message-equipe:', 'Transvia : Bonjour%dossier est complet%/notifications', 'personne prévenue');
select th.expect_error($q$select public.team_send('personne', 'pil5@test.ci', 'Bonjour', 'Votre dossier est complet')$q$, 'vient déjà', 'pas de double envoi');
select th.check_true(public.team_send('role', 'chauffeur_vtc', 'Chauffeurs', 'Réunion lundi') = (select count(*) from public.profile_roles where role = 'chauffeur_vtc' and status = 'actif'), 'message à un rôle : rôles actifs seulement');
select th.check_true(public.team_send('tous', null, 'Nouveau', 'Le fret est ouvert') = (select count(*) - 1 from public.profiles where status = 'actif'), 'message à tous, sauf l''auteur et les comptes bloqués');
reset role; update public.notifications set read_at = now() where profile_id = th.u(5)::uuid; set role authenticated;
select th.as_user(th.u(4)); select th.check_true((select sent = 1 and read_count = 1 and target = 'pil5@test.ci' from public.team_messages_list() where title = 'Bonjour'), 'messages envoyés : historique et lectures');

-- ===== Retrait d'accès =====
select th.as_user(th.u(1)); select public.team_set('pil4@test.ci', null);
select th.as_user(th.u(4)); select th.check_true(not public.is_staff() and public.pil_role() is null, 'accès retiré tout de suite'); select th.expect_error($q$select public.fin_pay('pil5@test.ci', 100, 'encore')$q$, 'Réservé', 'plus de versement après retrait');
select th.as_user(th.u(1)); select th.check_true((select count(*) >= 4 from public.admin_log where action like 'accès équipe%'), 'accès tracés au journal');
reset role;
select th.check_true(not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^(fin|pil|team)_' and has_function_privilege('anon', oid, 'execute')), 'visiteurs : aucune fonction de pilotage');
select th.check_true(not exists (select 1 from public.wallets w where w.balance_fcfa <> (select coalesce(sum(e.amount_fcfa), 0) from public.wallet_entries e where e.profile_id = w.profile_id)), 'cohérence globale : chaque solde = somme de son journal');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 19 PASSENT ==='; end $$;
