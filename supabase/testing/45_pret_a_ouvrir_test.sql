-- Tests réels du Lot 50 (prêt à ouvrir).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000500' || n::text $$;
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
create function th.tick() returns jsonb language plpgsql security definer as $$ begin perform set_config('request.jwt.claim.sub', '', false); return public.sys_tick(); end $$;
create function th.l(k text) returns jsonb language sql as $$ select public.launch_state()->k $$;
grant execute on all functions in schema th to anon, authenticated; revoke execute on function th.go(text), th.tick() from anon, authenticated, public;
-- 1 fondateur ; 2 admin ; 3 loueur réel ; 4 loueur d'essai ; 5 client.
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, case n when 4 then 'pret4@essai.transvia.invalid' else 'pret' || n || '@test.ci' end, jsonb_build_object('full_name', 'Pret ' || n, 'phone', '+225072250000' || n) from generate_series(1, 5) n;
select th.go('delete from public.profile_roles'); select th.go('delete from public.identity_checks'); select th.go('update public.profiles set staff_role = null');
select th.go('update public.profiles set staff_role = ''fondateur'' where id = th.u(1)::uuid'); select th.go('update public.profiles set staff_role = ''admin'' where id = th.u(2)::uuid');
set role authenticated; select th.as_user(th.u(1));
select th.check_true((th.l('test_accounts'))::int = 1, 'comptes d''essai comptés'); select th.check_true((th.l('topup_fake'))::boolean, 'recharge fictive détectée');
select th.check_true((th.l('admins'))::int = 1 and (th.l('my_devices'))::int = 0, 'équipe et appareils'); select th.check_true(th.l('partners') = '{}', 'aucun vrai partenaire au départ');
reset role; revoke execute on function public.wallet_topup_simulated(bigint) from authenticated; set role authenticated; select th.check_true(not (th.l('topup_fake'))::boolean, 'recharge fictive retirée : le point passe au vert');
reset role; grant execute on function public.wallet_topup_simulated(bigint) to authenticated;
-- Loueurs : un vrai et un d'essai, prêts tous les deux ; seul le vrai compte.
select th.go('update public.profiles set id_verified = true where id in (th.u(3)::uuid, th.u(4)::uuid)');
insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes) select th.u(n)::uuid, 'role', 'loueur', d, th.u(n) || '/' || gen_random_uuid(), 'image/jpeg', 1000 from generate_series(3, 4) n, public.role_catalog c, unnest(c.required_docs) d where c.role = 'loueur';
select th.go('insert into public.profile_roles (profile_id, role, status) values (th.u(3)::uuid, ''loueur'', ''actif''), (th.u(4)::uuid, ''loueur'', ''actif'')');
set role authenticated; select th.check_true(th.l('partners') = '{}', 'loueur sans annonce : pas encore prêt'); reset role;
select th.go('insert into public.rental_vehicles (owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status) select th.u(n)::uuid, (enum_range(null::public.rental_kind))[1], ''PO-'' || n, ''Berline'', ''Abidjan'', ''Cocody'', 20000, 50000, ''publiee'' from generate_series(3, 4) n');
set role authenticated; select th.check_true(th.l('partners') = '{"loueur": 1}', 'le vrai loueur compte, pas celui d''essai'); reset role;
select th.go('update public.profiles set status = ''bloque'' where id = th.u(3)::uuid'); set role authenticated; select th.check_true(th.l('partners') = '{}', 'un compte bloqué ne compte pas'); reset role;
-- Tâches automatiques
delete from public.sys_runs; set role authenticated; select th.check_true(th.l('tick_at') = 'null', 'aucun passage enregistré'); reset role; select th.tick(); select th.as_user(th.u(1));
set role authenticated; select th.check_true(th.l('tick_at') <> 'null' and th.l('tick_errors') = '[]', 'passage enregistré, sans erreur'); reset role;
alter function public.wish_sweep() rename to wish_sweep_x; select th.tick(); select th.as_user(th.u(1)); set role authenticated; select th.check_true(jsonb_array_length(th.l('tick_errors')) = 1 and th.l('tick_errors')->>0 like 'wish_sweep : ERREUR%', 'une tâche en panne est nommée'); reset role; alter function public.wish_sweep_x() rename to wish_sweep;
select th.tick(); select th.check_true((select count(*) from public.sys_runs) = 1, 'une seule ligne gardée'); select th.as_user(th.u(1));
-- Points cochés à la main
set role authenticated; select public.launch_mark('emails', true, '  Brevo  '); select th.check_true(th.l('marks')->'emails'->>'note' = 'Brevo', 'coché avec une note'); select public.launch_mark('emails', true, ''); select th.check_true(th.l('marks')->'emails'->>'note' = '', 'cocher deux fois remplace');
select public.launch_mark('emails', false); select th.check_true(th.l('marks') = '{}', 'remis à faire'); select th.expect_error($$select public.launch_mark('paiement', true)$$, 'launch_marks_key_check', 'un point mesuré ne se coche pas');
reset role; select th.check_true((select count(*) from public.admin_log where action = 'ouverture' and actor_id = th.u(1)::uuid) = 3, 'chaque coche est au journal'); set role authenticated;
-- Droits
select th.as_user(th.u(2)); select th.expect_error('select public.launch_state()', 'Réservé au Fondateur', 'admin'); select th.expect_error($$select public.launch_mark('emails', true)$$, 'Réservé au Fondateur', 'admin (cocher)');
select th.as_user(th.u(5)); select th.expect_error('select public.launch_state()', 'Réservé au Fondateur', 'client'); select th.expect_error('select * from public.sys_runs', 'permission denied', 'table fermée'); select th.expect_error('select * from public.launch_marks', 'permission denied', 'table des coches fermée');
select th.as_user(null); set role anon; select th.expect_error('select public.launch_state()', 'permission denied', 'visiteur'); reset role;
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 23, 'visiteur : toujours 23 fonctions');
do $$ begin raise notice '=== LOT 50 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
