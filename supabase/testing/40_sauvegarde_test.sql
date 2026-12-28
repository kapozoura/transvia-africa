-- Tests réels du Lot 42 (sauvegarde).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000420' || n::text $$;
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
create function th.n(p text) returns bigint language plpgsql security definer as $$ declare v bigint; begin execute 'select count(*) from ' || p into v; return v; end $$;
create function th.sess(n int) returns void language plpgsql as $$ begin perform th.as_user(th.u(n)); perform set_config('request.jwt.claims', jsonb_build_object('sub', th.u(n), 'session_id', 'dddddddd-0000-0000-0000-00000000000' || n)::text, false); end $$;
grant execute on all functions in schema th to anon, authenticated;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'sauve' || n || '@test.ci', jsonb_build_object('full_name', 'Sauve ' || n, 'phone', '+225072288000' || n) from generate_series(1, 3) n;
update public.profiles set staff_role = 'fondateur' where id = th.u(1)::uuid; update public.profiles set staff_role = 'admin' where id = th.u(2)::uuid;
insert into auth.sessions (id, user_id, created_at) select ('dddddddd-0000-0000-0000-00000000000' || n)::uuid, th.u(n)::uuid, now() - interval '1 hour' from generate_series(1, 3) n;
delete from public.admin_log where action = 'sauvegarde';
set role anon; select th.as_user(null); select th.expect_error('select public.backup_all()', 'permission denied', 'visiteur'); select th.expect_error('select public.backup_state()', 'permission denied', 'visiteur (état)');
set role authenticated; select th.sess(3); select th.expect_error('select public.backup_all()', 'Réservé', 'client'); select th.sess(2); select th.expect_error('select public.backup_all()', 'Réservé', 'admin'); select th.expect_error('select public.backup_state()', 'Réservé', 'admin (état)');
select th.sess(1); select th.expect_error('select public.backup_all()', 'reconnectez-vous', 'fondateur connecté depuis longtemps'); select th.check_true(not (public.backup_state()->>'fresh')::boolean and public.backup_state()->>'last_at' is null, 'état : jamais faite');
reset role; update auth.sessions set created_at = now() where user_id = th.u(1)::uuid; set role authenticated; select th.sess(1);
create temp table b as select public.backup_all() as j;
select th.check_true((select j->>'format' = 'transvia-1' and jsonb_array_length(j->'accounts') = th.n('auth.users') and jsonb_array_length(j->'tables'->'profiles') = th.n('public.profiles') and jsonb_array_length(j->'tables'->'wallet_entries') = th.n('public.wallet_entries') from b), 'tout y est');
select th.check_true((select not j->'tables' ?| array['push_keys', 'push_devices', 'vtc_live', 'sec_pin_unlocks'] and j::text not like '%encrypted_password%' from b), 'ni clés, ni connexions, ni mots de passe');
select th.check_true((select count(*) from b, jsonb_object_keys(j->'tables')) + cardinality(array(select jsonb_array_elements_text(j->'skipped') from b)) = th.n('pg_class where relkind = ''r'' and relnamespace = ''public''::regnamespace'), 'aucune table oubliée');
select th.expect_error('select public.backup_all()', 'attendez une minute', 'pas deux de suite'); select th.expect_error('select public.backup_size()', 'permission denied', 'taille : interne');
select th.check_true(public.backup_state()->>'last_at' is not null and th.n('public.notifications where topic = ''sauvegarde''') >= 1 and th.n('public.admin_log where action = ''sauvegarde''') = 1, 'notée au journal, fondateurs prévenus');
reset role; do $$ begin raise notice '=== LOT 42 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
