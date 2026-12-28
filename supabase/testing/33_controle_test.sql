-- Tests réels du Lot 36 (contrôle avant ouverture).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000360' || n::text $$;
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
create function th.name(n int) returns text language sql security definer as $$ select full_name || '/' || coalesce(phone, '-') from public.profiles where id = th.u(n)::uuid $$;
grant execute on all functions in schema th to anon, authenticated;
-- 1 vérifié, 2 pas vérifié, 3 admin
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'ctl' || n || '@test.ci', jsonb_build_object('full_name', 'Ctl ' || n, 'phone', '+225072255666' || n) from generate_series(1, 3) n;
update public.profiles set id_verified = true where id = th.u(1)::uuid; update public.profiles set staff_role = 'admin' where id = th.u(3)::uuid;
set role authenticated; select th.as_user(th.u(1));
select th.expect_error(format('update public.profiles set full_name = ''Autre Nom'' where id = %L', th.u(1)), 'Votre identité est vérifiée', 'nom bloqué après vérification');
update public.profiles set full_name = 'Ctl 1', phone = '+2250700000001', city = 'Bouaké' where id = th.u(1)::uuid;
select th.check_true(th.name(1) = 'Ctl 1/+2250700000001', 'téléphone et ville restent modifiables');
select th.expect_error(format('update public.profiles set phone = ''<script>'' where id = %L', th.u(1)), 'invalide', 'téléphone contrôlé');
select th.expect_error(format('update public.profiles set id_verified = true where id = %L', th.u(1)), 'permission denied', 'pas d''auto-vérification');
select th.expect_error(format('select public.sec_rename(%L, ''Autre Nom'', ''x'')', th.u(1)), 'Réservé', 'renommer : équipe seulement');
select th.as_user(th.u(2)); update public.profiles set full_name = 'Nouveau Nom' where id = th.u(2)::uuid; select th.check_true(th.name(2) like 'Nouveau Nom/%', 'nom libre avant vérification');
select th.expect_error(format('update public.profiles set full_name = '' '' where id = %L', th.u(2)), '2 à 80', 'nom vide');
update public.profiles set full_name = 'Pirate' where id = th.u(1)::uuid; select th.check_true(th.name(1) like 'Ctl 1/%', 'jamais le nom d''un autre');
select th.as_user(th.u(3)); select th.expect_error(format('select public.sec_rename(%L, ''Autre Nom'', '''')', th.u(1)), 'Motif', 'motif obligatoire');
select public.sec_rename(th.u(1)::uuid, 'Nom Marié', 'Acte de mariage vu'); select th.check_true(th.name(1) like 'Nom Marié/%', 'l''équipe corrige');
reset role;
select th.check_true((select count(*) = 1 from public.admin_log where target_profile_id = th.u(1)::uuid and action = 'nom changé : Ctl 1 → Nom Marié'), 'noté au journal');
select th.check_true((select count(*) = 6 from information_schema.role_table_grants where table_schema = 'public' and grantee = 'anon' and privilege_type = 'SELECT'), 'visiteurs : six tables publiques seulement');
select th.check_true((select count(*) = 0 from information_schema.role_table_grants where table_schema = 'public' and grantee in ('anon', 'authenticated') and privilege_type in ('INSERT', 'UPDATE', 'DELETE')), 'aucune écriture directe');
select th.check_true((select count(*) = 0 from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity), 'règles de lecture sur toutes les tables');
select th.check_true((select count(*) = 0 from pg_policies where schemaname = 'public' and qual ~ '(?<!SELECT )auth\.uid\(\)'), 'règles calculées une fois par requête');
select th.check_true((select count(*) = 16 from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 'visiteurs : seize fonctions, pas une de plus');
set role authenticated; select th.as_user(th.u(2));
select th.check_true((select count(*) = 1 from public.profiles) and (select count(*) = 1 from public.wallets) and (select count(*) = 0 from public.bus_bookings) and (select count(*) = 0 from public.wallet_entries) and (select count(id) = 0 from public.vtc_rides) and (select count(id) = 0 from public.colis_parcels) and (select count(*) = 0 from public.identity_checks) and (select count(id) = 0 from public.documents), 'une personne ne lit que ses propres lignes');
reset role; select th.as_user(null); drop schema th cascade;
