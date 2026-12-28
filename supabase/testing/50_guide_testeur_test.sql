-- Tests réels du Lot 56 (guide du testeur, identité d'essai).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000540' || n::text $$;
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
create function th.err(p text) returns bigint language plpgsql security definer as $$ declare v bigint; begin execute 'select ' || p || ' from public.app_errors' into v; return v; end $$;
create function th.q(p text) returns text language plpgsql security definer as $$ declare v text; begin execute p into v; return v; end $$;
grant execute on all functions in schema th to anon, authenticated; revoke execute on function th.go(text) from anon, authenticated, public;
create or replace function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000560' || n::text $$;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'g' || n || case when n < 5 then '@test.ci' else '@essai.transvia.invalid' end, jsonb_build_object('full_name', 'Guide ' || n, 'phone', '+225072256000' || n) from generate_series(1, 5) n;
select th.go('update public.profiles set staff_role = null'); select th.go('update public.profiles set staff_role = ''fondateur'' where id = th.u(1)::uuid'); select th.go('update public.pay_config set mode = ''essai'', sim = true'); delete from public.service_closures;
select th.go('insert into public.wallets (profile_id, balance_fcfa) select th.u(n)::uuid, 900000 from generate_series(1, 5) n on conflict (profile_id) do update set balance_fcfa = 900000');
select th.go('insert into public.profile_roles (profile_id, role, status) values (th.u(4)::uuid, ''loueur'', ''actif''), (th.u(5)::uuid, ''loueur'', ''actif'')');
create function th.car(n int) returns void language plpgsql security definer as $$ declare v public.rental_vehicles; begin set local session_replication_role = replica; select * into v from public.rental_vehicles limit 1; v.id := th.u(n)::uuid; v.owner_id := th.u(n)::uuid; v.plate := 'GD-' || n; v.status := 'publiee'; v.available := true; v.self_drive := true; v.price_day_fcfa := 20000; v.deposit_fcfa := 50000; insert into public.rental_vehicles select v.*; set local session_replication_role = origin; end $$; select th.car(4), th.car(5);
create function th.rent(n int) returns text language sql security definer as $$ select format('select public.rental_request(%L, %L, %L, false, ''CI123456'', true, 70000)', th.u(n), public.rental_today(), public.rental_today()) $$; grant execute on function th.rent(int) to authenticated;
create function th.step(p text) returns text language sql as $$ select public.guide_mine()->'steps'->>p $$; grant execute on function th.step(text) to authenticated;

set role anon; select th.as_user(null); select th.expect_error('select public.guide_mine()', 'permission denied', 'visiteur : rien'); set role authenticated; select th.as_user(th.u(2));
select th.expect_error(format('select public.guide_steps(%L)', th.u(3)), 'permission denied', 'parcours des autres invisible'); select th.expect_error('update public.profiles set id_test = true', 'permission denied', 'case jamais cochée à la main');
select th.check_true((select count(*) from jsonb_object_keys(public.guide_mine()->'steps')) = 10 and th.step('vtc') = 'a_faire' and public.guide_mine()->>'identity' = 'aucune', 'dix étapes, rien de fait');
select th.expect_error(th.rent(5), 'Identité à vérifier', 'sans identité : pas de location'); select th.expect_error($$select public.pay_withdraw('wave', 5000, '0700000001', gen_random_uuid())$$, 'Faites vérifier', 'sans identité : pas de retrait');
select public.guide_identity(); select th.check_true(public.guide_mine()->>'identity' = 'essai' and not (select id_verified from public.profiles where id = th.u(2)::uuid), 'identité d''essai, jamais une vraie');
select th.expect_error(th.rent(4), 'vraie personne', 'voiture d''une vraie personne : refusée'); do $$ begin execute th.rent(5); end $$; select th.check_true(th.step('location') = 'en_cours', 'voiture fictive : réservée');
select public.pay_withdraw('wave', 5000, '0700000001', gen_random_uuid()); select th.check_true(th.step('retrait') = 'en_cours', 'retrait fictif lancé'); select th.expect_error('select public.carpool_women_request()', '', 'trajets entre femmes : vraie identité'); select th.check_true(not exists (select 1 from public.identity_checks where profile_id = th.u(2)::uuid), 'aucune pièce inventée');
select public.vtc_book('Cocody', 'Plateau', 'standard'); select th.check_true(th.step('vtc') = 'en_cours', 'course en cours'); reset role; select th.go('update public.vtc_rides set status = ''terminee'', driver_net_fcfa = price_fcfa, ended_at = now() where passenger_id = th.u(2)::uuid'); set role authenticated; select th.check_true(th.step('vtc') = 'fait', 'course faite');
select public.sup_bug('idee', 'Tout est clair, bravo à vous', '/essai'); select th.check_true(th.step('avis') = 'fait', 'avis donné');
select th.as_user(th.u(1)); select th.check_true((select (x->>'steps')::int = 4 from jsonb_array_elements(public.err_board()->'testers') x where x->>'who' = 'Guide 2'), 'l''équipe voit l''avancement');
-- Fin des essais : elle ne vaut plus rien
select public.pay_mode_set('ferme'); select th.as_user(th.u(2)); select th.check_true(public.guide_mine()->>'identity' = 'aucune', 'hors essai : sans valeur'); select th.expect_error('select public.guide_identity()', 'terminée', 'hors essai : plus d''identité d''essai'); select th.as_user(th.u(1)); select public.pay_mode_set('essai');
reset role; update auth.users set email = replace(email, 'essai.transvia.invalid', 'essai.transvia.com') where email like '%@essai.transvia.invalid'; select th.check_true(not public.id_test_ok(th.u(2)::uuid), 'comptes fictifs effacés : sans valeur');
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 27, 'visiteur : 27 fonctions, comme avant');
do $$ begin raise notice '=== LOT 56 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
