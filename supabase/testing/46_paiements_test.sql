-- Tests réels du Lot 51 (recharges et retraits).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000510' || n::text $$;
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
create function th.go(p text) returns void language plpgsql security definer as $$ begin set local session_replication_role = replica; execute p; set local session_replication_role = origin; end $$;
create function th.bal(n int) returns bigint language sql security definer as $$ select balance_fcfa from public.wallets where profile_id = th.u(n)::uuid $$;
create function th.o(p uuid) returns public.pay_orders language sql security definer as $$ select o from public.pay_orders o where id = p $$;
create function th.k(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000005120' || lpad(n::text, 2, '0'))::uuid $$;
-- Joue le site : prend le travail avec un ticket, comme l'opérateur le ferait répondre.
create function th.take() returns jsonb language plpgsql security definer as $$ begin perform set_config('request.jwt.claim.sub', '', false); update public.pay_orders set next_check = now(), taken_at = null; return public.pay_take(public.pay_ticket()); end $$;
create function th.done(p uuid, r jsonb) returns int language plpgsql security definer as $$ begin perform set_config('request.jwt.claim.sub', '', false); return public.pay_done(public.pay_ticket(), jsonb_build_array(jsonb_build_object('id', p) || r)); end $$;
create function th.gap() returns bigint language plpgsql security definer as $$ declare v bigint; old text := current_setting('request.jwt.claim.sub', true); begin perform set_config('request.jwt.claim.sub', th.u(1), false); select abs(gap_fcfa) + abs(entries_gap_fcfa) into v from public.fin_overview(); perform set_config('request.jwt.claim.sub', coalesce(old, ''), false); return v; end $$;
grant execute on all functions in schema th to anon, authenticated; revoke execute on function th.go(text), th.take(), th.done(uuid, jsonb), th.gap() from anon, authenticated, public;
-- 1 fondateur ; 2 finance ; 3 client vérifié ; 4 client non vérifié ; 5 autre client vérifié ; 6 admin.
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'mobile' || n || '@test.ci', jsonb_build_object('full_name', 'Payeur ' || n, 'phone', '+225072251000' || n) from generate_series(1, 6) n;
select th.go('update public.profiles set staff_role = null'); select th.go('update public.profiles set staff_role = ''fondateur'' where id = th.u(1)::uuid'); select th.go('update public.profiles set staff_role = ''finance'' where id = th.u(2)::uuid'); select th.go('update public.profiles set staff_role = ''admin'' where id = th.u(6)::uuid');
select th.go('update public.profiles set id_verified = true where id in (th.u(1)::uuid, th.u(3)::uuid, th.u(5)::uuid)');
create temp table g as select th.gap() v; create temp table t (k text primary key, id uuid); grant all on t to authenticated;
create function pg_temp.i(p text) returns uuid language sql as $$ select id from t where k = p $$;

-- ===== Recharge =====
set role authenticated; select th.as_user(th.u(3));
select th.expect_error('select public.wallet_topup_simulated(5000)', 'permission denied', 'ancienne recharge fermée');
select th.expect_error(format('select public.pay_start(''wave'', %s, ''0700000001'', gen_random_uuid())', x), 'Montant', 'montant refusé : ' || x) from unnest(array['0', '-5000', '499', '500001', 'null']) x;
select th.expect_error('select public.pay_start(''paypal'', 5000, ''0700000001'', gen_random_uuid())', 'Choisissez', 'opérateur inconnu'); select th.expect_error(format('select public.pay_start(''wave'', 5000, %L, gen_random_uuid())', x), 'Numéro ivoirien', 'numéro refusé : ' || x) from unnest(array['', '070000', '0900000001', '+33612345678']) x;
insert into t values ('a', public.pay_start('wave', 5000, '+225 07 00 00 00 01', th.k(1)));
select th.check_true(public.pay_start('wave', 5000, '0700000001', th.k(1)) = pg_temp.i('a') and jsonb_array_length(public.pay_mine()) = 1, 'double clic : un seul paiement');
select th.check_true((th.o(pg_temp.i('a'))).phone = '+2250700000001' and not (th.o(pg_temp.i('a'))).live, 'numéro mis en forme, paiement d''essai'); select th.check_true(th.bal(3) = 0, 'rien n''est crédité au départ');
select th.expect_error(format('select public.pay_fake_answer(%L, true)', pg_temp.i('a')), 'n''attend plus', 'pas de réponse avant l''ouverture chez l''opérateur');
reset role; select th.check_true((select count(*) from net.calls where url like '%/api/paiements') >= 1, 'le site est appelé');
select th.check_true(th.take()->'jobs'->0->>'job' = 'creer', 'travail : créer le paiement'); select th.done(pg_temp.i('a'), '{"state": "cree", "url": "/wallet/paiement/x/operateur"}'); select th.check_true((th.o(pg_temp.i('a'))).status = 'attente', 'en attente de la personne');
select th.done(pg_temp.i('a'), '{"state": "attente"}'); select th.check_true(th.bal(3) = 0, 'toujours rien tant que l''opérateur ne confirme pas');
set role authenticated; select th.as_user(th.u(5)); select th.expect_error(format('select public.pay_fake_answer(%L, true)', pg_temp.i('a')), 'n''attend plus', 'répondre pour un autre'); select th.check_true(public.pay_mine(pg_temp.i('a')) = '[]', 'paiement d''un autre invisible');
select th.as_user(th.u(3)); select public.pay_fake_answer(pg_temp.i('a'), true); select th.check_true(th.bal(3) = 0, 'accepter ne crédite pas : seul l''opérateur confirme'); reset role;
select th.check_true((select j->>'fake' from jsonb_array_elements(th.take()->'jobs') j where j->>'id' = pg_temp.i('a')::text) = 'accepte', 'réponse transmise au faux opérateur');
select th.done(pg_temp.i('a'), '{"state": "reussi", "amount": 5000, "fee": 50}'); select th.check_true(th.bal(3) = 5000, 'crédité'); select th.done(pg_temp.i('a'), '{"state": "reussi", "amount": 5000, "fee": 50}') from generate_series(1, 3); select th.done(pg_temp.i('a'), '{"state": "echoue"}');
select th.check_true(th.bal(3) = 5000 and (th.o(pg_temp.i('a'))).status = 'reussi', 'confirmé quatre fois : crédité une seule fois'); select th.check_true((select count(*) from public.notifications where profile_id = th.u(3)::uuid and title = 'Recharge reçue') = 1, 'la personne est prévenue');
select th.check_true((select kind = 'recharge_simulee' from public.wallet_entries where profile_id = th.u(3)::uuid), 'argent d''essai marqué comme fictif'); select th.check_true(th.gap() = (select v from g), 'comptabilité juste après une recharge');

-- Refus, puis confirmation tardive ; montant différent ; expiration
set role authenticated; select th.as_user(th.u(3)); insert into t values ('b', public.pay_start('orange', 3000, '0700000001', th.k(2))), ('c', public.pay_start('mtn', 4000, '0500000001', th.k(3))), ('d', public.pay_start('wave', 1000, '0700000001', th.k(4)));
select th.expect_error('select public.pay_start(''wave'', 1000, ''0700000001'', gen_random_uuid())', 'Trois recharges', 'trois en cours au plus'); reset role;
select th.done(id, '{"state": "cree", "url": "/wallet/x"}') from t where k in ('b', 'c', 'd');
select th.done(pg_temp.i('b'), '{"state": "echoue", "reason": "Solde Orange insuffisant"}'); select th.check_true((th.o(pg_temp.i('b'))).status = 'echoue' and (th.o(pg_temp.i('b'))).reason = 'Solde Orange insuffisant' and th.bal(3) = 5000, 'refusé avec le motif');
select th.done(pg_temp.i('b'), '{"state": "reussi", "amount": 3000}'); select th.check_true(th.bal(3) = 8000, 'confirmé après un refus : la personne a payé, elle est créditée');
select th.done(pg_temp.i('c'), '{"state": "reussi", "amount": 400000}'); select th.check_true(th.bal(3) = 8000 and (th.o(pg_temp.i('c'))).status = 'ecart', 'montant différent : rien n''est crédité'); select th.check_true((select count(*) from public.notifications where profile_id in (th.u(1)::uuid, th.u(2)::uuid) and title = 'Paiement à regarder') = 2, 'la Finance est prévenue');
update public.pay_orders set created_at = now() - interval '40 minutes' where id = pg_temp.i('d'); select public.pay_sweep(); select th.check_true((th.o(pg_temp.i('d'))).status = 'expire', 'expiré après 30 minutes'); select th.done(pg_temp.i('d'), '{"state": "reussi", "amount": 1000}'); select th.check_true(th.bal(3) = 9000, 'payé en retard : crédité quand même');
update public.pay_orders set created_at = now() - interval '3 days', status = 'expire' where id = pg_temp.i('d'); select th.check_true(jsonb_array_length(th.take()->'jobs') = 0, 'plus de question après 2 jours'); update public.pay_orders set status = 'reussi' where id = pg_temp.i('d');
-- Plafond du mois
set role authenticated; select th.as_user(th.u(4)); insert into t values ('e', public.pay_start('wave', 150000, '0700000004', th.k(1))); select th.expect_error('select public.pay_start(''wave'', 60000, ''0700000004'', gen_random_uuid())', 'faites vérifier votre identité', 'plafond sans identité vérifiée');
select th.expect_error('select public.pay_withdraw(''wave'', 1000, ''0700000004'', gen_random_uuid())', 'vérifier votre identité', 'retrait sans identité vérifiée'); reset role;
update public.pay_orders set created_at = now() - interval '40 minutes' where id = pg_temp.i('e'); select public.pay_sweep(); select th.check_true((th.o(pg_temp.i('e'))).status = 'echoue', 'opérateur injoignable : fermé sans rien prendre');

-- ===== Retrait =====
select public.wallet_post(th.u(3)::uuid, 1000000, 'recharge_simulee', 'essai', null);
set role authenticated; select th.as_user(th.u(3)); select th.expect_error('select public.pay_withdraw(''wave'', 500, ''0700000001'', gen_random_uuid())', '1 000 FCFA au moins', 'retrait trop petit'); select th.as_user(th.u(5)); select th.expect_error('select public.pay_withdraw(''wave'', 5000, ''0700000005'', gen_random_uuid())', 'Solde insuffisant', 'retrait sans argent');
select th.as_user(th.u(3)); insert into t values ('r', public.pay_withdraw('wave', 10000, '0700000001', th.k(10))); select th.check_true(public.pay_withdraw('wave', 10000, '0700000001', th.k(10)) = pg_temp.i('r') and th.bal(3) = 999000, 'double clic : retiré une seule fois, tout de suite du Wallet'); reset role;
select th.check_true((select count(*) from public.notifications where profile_id = th.u(3)::uuid and title = 'Retrait vers un nouveau numéro') = 1, 'nouveau numéro : la personne est prévenue'); select th.check_true(th.gap() = (select v from g), 'comptabilité juste pendant un retrait');
select th.check_true(th.take()->'jobs'->0->>'job' = 'verser' and (th.o(pg_temp.i('r'))).status = 'envoi', 'marqué « envoi » avant de partir'); select th.check_true(th.take()->'jobs'->0->>'job' = 'verifier_versement', 'ensuite on vérifie, on ne renvoie pas');
select th.done(pg_temp.i('r'), '{"state": "absent"}'); select th.check_true((th.o(pg_temp.i('r'))).status = 'envoi', 'introuvable trop tôt : on attend');
select th.done(pg_temp.i('r'), '{"state": "reussi", "amount": 10000, "fee": 100}'); select th.done(pg_temp.i('r'), '{"state": "echoue"}'); select th.check_true(th.bal(3) = 999000 and (th.o(pg_temp.i('r'))).status = 'reussi', 'envoyé : un refus tardif ne rend pas l''argent');
set role authenticated; select th.as_user(th.u(3)); insert into t values ('s', public.pay_withdraw('mtn', 20000, '0500000001', th.k(11))); reset role; select th.take(); select th.done(pg_temp.i('s'), '{"state": "echoue", "reason": "Numéro sans compte"}') from generate_series(1, 3);
select th.check_true(th.bal(3) = 999000 and (th.o(pg_temp.i('s'))).refunded, 'refusé trois fois : rendu une seule fois'); select th.done(pg_temp.i('s'), '{"state": "reussi", "amount": 20000}'); select th.check_true((th.o(pg_temp.i('s'))).status = 'ecart', 'payé après avoir été rendu : signalé'); select th.check_true(th.gap() = (select v from g), 'comptabilité juste après un retrait rendu');
set role authenticated; select th.as_user(th.u(3)); insert into t values ('u', public.pay_withdraw('wave', 2000, '0700000001', th.k(12))); reset role; update public.pay_orders set created_at = now() - interval '10 minutes' where id = pg_temp.i('u');
select th.take(); select th.done(pg_temp.i('u'), '{"state": "absent"}'); select th.check_true((th.o(pg_temp.i('u'))).status = 'a_envoyer', 'introuvable : renvoyé'); select th.take(); select th.done(pg_temp.i('u'), '{"state": "absent"}'); select th.take(); select th.done(pg_temp.i('u'), '{"state": "absent"}'); select th.check_true((th.o(pg_temp.i('u'))).status = 'ecart' and th.bal(3) = 997000, 'trois envois au plus, puis la Finance décide');

-- Gros retrait
set role authenticated; select th.as_user(th.u(3)); insert into t values ('v', public.pay_withdraw('wave', 300000, '0700000001', th.k(13))), ('w', public.pay_withdraw('wave', 250000, '0700000001', th.k(14))), ('x', public.pay_withdraw('wave', 210000, '0700000001', th.k(15)));
select th.expect_error('select public.pay_withdraw(''wave'', 230000, ''0700000001'', gen_random_uuid())', 'million', 'un million par jour au plus'); select public.pay_cancel(pg_temp.i('x')); select th.expect_error(format('select public.pay_cancel(%L)', pg_temp.i('x')), 'plus être annulé', 'annuler deux fois'); select th.check_true(th.bal(3) = 447000, 'annulé : argent rendu une fois');
select th.expect_error(format('select public.pay_decide(%L, true, '''')', pg_temp.i('v')), 'Finance', 'le client ne valide pas'); select th.as_user(th.u(6)); select th.expect_error(format('select public.pay_decide(%L, true, '''')', pg_temp.i('v')), 'Finance', 'l''Admin ne valide pas'); select th.expect_error('select public.pay_board()', 'Finance', 'l''Admin ne voit pas les paiements');
reset role; select th.take(); select th.check_true((th.o(pg_temp.i('v'))).status = 'a_valider', 'rien ne part sans validation');
set role authenticated; select th.as_user(th.u(2)); select th.check_true(jsonb_array_length(public.pay_board()->'rows') > 5 and (public.pay_board()->'rows'->0->>'urgent')::boolean, 'la Finance voit d''abord ce qui presse'); select public.pay_decide(pg_temp.i('v'), true, ''); select th.expect_error(format('select public.pay_decide(%L, false, ''trop tard'')', pg_temp.i('v')), 'Déjà traité', 'une seule décision');
select th.expect_error(format('select public.pay_decide(%L, false, '''')', pg_temp.i('w')), 'Expliquez', 'refus sans motif'); select public.pay_decide(pg_temp.i('w'), false, 'Compte à vérifier'); select th.check_true(th.bal(3) = 697000 and (th.o(pg_temp.i('v'))).status = 'a_envoyer', 'validé d''un côté, rendu de l''autre');
-- Écarts : recharge créditée du montant annoncé, retrait perdu rendu, retrait payé et rendu repris
select public.pay_decide(pg_temp.i('c'), true, 'Vérifié chez l''opérateur'); select th.check_true(th.bal(3) = 1097000, 'écart de recharge : montant réellement reçu'); select th.as_user(th.u(3)); select th.check_true((public.pay_mine(pg_temp.i('c'))->0->>'amount_fcfa')::int = 400000, 'la personne voit le montant reçu'); select th.as_user(th.u(2)); select public.pay_decide(pg_temp.i('u'), false, 'Jamais parti'); select th.check_true(th.bal(3) = 1099000, 'versement perdu : rendu'); select public.pay_decide(pg_temp.i('s'), true, 'Bien reçu par la personne'); select th.check_true(th.bal(3) = 1079000, 'payé et rendu : repris');
reset role; select th.check_true(th.gap() = (select v from g), 'comptabilité juste après les décisions'); select th.check_true((select count(*) from public.admin_log where action like 'paiement TVP-%') = 5, 'décisions au journal');
select public.wallet_post(th.u(1)::uuid, 400000, 'recharge_simulee', 'essai', null); set role authenticated; select th.as_user(th.u(1)); insert into t values ('y', public.pay_withdraw('wave', 300000, '0700000009', th.k(16))); select th.expect_error(format('select public.pay_decide(%L, true, '''')', pg_temp.i('y')), 'propre paiement', 'le Fondateur ne valide pas le sien'); reset role;
-- Code PIN
insert into public.sec_pins (profile_id, hash) values (th.u(3)::uuid, extensions.crypt('4071', extensions.gen_salt('bf', 4))); set role authenticated; select th.as_user(th.u(3)); select th.expect_error('select public.pay_withdraw(''wave'', 1000, ''0700000001'', gen_random_uuid())', 'Code PIN', 'retrait sans le code PIN'); reset role;
-- Tickets
set role anon; select th.as_user(null); select th.expect_error('select public.pay_take(''faux'')', 'Accès refusé', 'ticket faux'); select th.expect_error('select public.pay_done(repeat(''0'', 64), ''[]'')', 'Accès refusé', 'réponse sans ticket'); reset role;
create temp table k as select public.pay_ticket() v; select public.pay_take((select v from k)); select th.expect_error(format('select public.pay_take(%L)', (select v from k)), 'Accès refusé', 'ticket à usage unique');
-- Réglage
set role authenticated; select th.as_user(th.u(2)); select th.expect_error('select public.pay_mode_set(''ferme'')', 'Fondateur', 'la Finance ne ferme pas'); select th.as_user(th.u(1)); select th.expect_error('select public.pay_mode_set(''reel'')', 'Aucun vrai opérateur', 'réel impossible sans opérateur'); select public.pay_mode_set('ferme');
select th.as_user(th.u(5)); select th.expect_error('select public.pay_start(''wave'', 1000, ''0700000005'', gen_random_uuid())', 'fermés', 'recharges fermées'); select th.as_user(th.u(1)); select public.pay_mode_set('essai'); select th.check_true((public.launch_state()->>'topup_fake')::boolean, 'Prêt à ouvrir : toujours fictif'); reset role;
select th.expect_error('update public.pay_config set mode = ''reel''', 'argent fictif', 'argent fictif : passage au réel impossible, même dans la base');
-- Droits
set role authenticated; select th.as_user(th.u(3)); select th.expect_error('select * from public.pay_orders', 'permission denied', 'table fermée'); select th.expect_error('select public.pay_apply(''{}'')', 'permission denied', 'crédit interne'); select th.expect_error('select public.pay_ticket()', 'permission denied', 'ticket interne'); select th.expect_error(format('select public.pay_give_back(%L)', pg_temp.i('r')), 'permission denied', 'rendu interne'); reset role;
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 25, 'visiteur : 25 fonctions, les deux nouvelles exigent un ticket'); select th.check_true('pay_tickets' = any(public.backup_skip()), 'tickets hors sauvegarde');
do $$ begin raise notice '=== LOT 51 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
