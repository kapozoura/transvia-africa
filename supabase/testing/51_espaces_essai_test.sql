-- Tests réels du Lot 57 (espaces partenaires d'essai).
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
create or replace function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000570' || n::text $$;
-- 1 Fondateur, 2 testeur, 3 autre vraie personne, 4 et 5 comptes fictifs.
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 's' || n || case when n < 4 then '@test.ci' else '@essai.transvia.invalid' end, jsonb_build_object('full_name', 'Espace ' || n, 'phone', '+225072257000' || n) from generate_series(1, 5) n;
select th.go('update public.profiles set staff_role = null'); select th.go('update public.profiles set staff_role = ''fondateur'' where id = th.u(1)::uuid'); select th.go('update public.profiles set id_verified = true where id in (th.u(4)::uuid, th.u(5)::uuid)'); select th.go('update public.pay_config set mode = ''essai'', sim = true, sim_error = null'); delete from public.service_closures;
select th.go('insert into public.wallets (profile_id, balance_fcfa) select th.u(n)::uuid, 900000 from generate_series(1, 5) n on conflict (profile_id) do update set balance_fcfa = 900000'); select th.go('update public.vtc_drivers set online = false'); select th.go('update public.vtc_rides set status = ''expiree'' where status = ''demande''');
create function th.run() returns int language plpgsql security definer as $$ declare n int; s text := current_setting('request.jwt.claim.sub', true); begin n := public.sim_run(); perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', s, false); return n; end $$; grant execute on function th.run() to authenticated;
create function th.obj(p text) returns uuid language sql security definer as $$ select object_id from public.test_spaces where profile_id = th.u(2)::uuid and role::text = p order by id desc limit 1 $$; grant execute on function th.obj(text) to authenticated;
set role anon; select th.as_user(null); select th.expect_error('select public.space_open(''loueur'')', 'permission denied', 'visiteur : rien'); set role authenticated; select th.as_user(th.u(2));
select th.expect_error('select * from public.test_spaces', 'permission denied', 'table fermée'); select th.expect_error('select public.space_end()', 'permission denied', 'fin : réservée au site'); select th.expect_error('select public.space_open(''compagnie'')', 'en un clic', 'compagnie : dossier habituel');
select public.space_open(r::public.transvia_role) from unnest(array['chauffeur_vtc', 'coursier', 'loueur', 'chauffeur_fret', 'conducteur_covoiturage']) r; select th.check_true(jsonb_array_length(public.space_mine()->'open') = 5, 'cinq espaces ouverts'); select th.expect_error('select public.space_open(''loueur'')', 'déjà ce métier', 'une seule fois');
reset role; select th.check_true(not exists (select 1 from public.notifications where body like '%TE-%-SI%'), 'l''équipe n''est pas dérangée'); set role authenticated;
-- Jamais une vraie personne
select th.as_user(th.u(3)); select public.vtc_book('Cocody', 'Plateau', 'standard'); select th.as_user(th.u(2)); select public.vtc_set_online(true, th.obj('chauffeur_vtc'), 'Cocody'); select th.check_true((select count(*) from public.vtc_open_requests()) = 0, 'demande d''une vraie personne invisible');
reset role; create temp table rr as select id from public.vtc_rides where passenger_id = th.u(3)::uuid; grant select on rr to authenticated; set role authenticated; select th.expect_error('select public.vtc_accept((select id from rr))', 'clients fictifs', 'et impossible à prendre');
reset role; select th.go('update public.profiles set id_verified = true where id = th.u(3)::uuid'); set role authenticated; select th.as_user(th.u(3)); select th.expect_error(format('select public.rental_request(%L, %L, %L, false, ''CI123456'', true, 75000)', th.obj('loueur'), current_date + 5, current_date + 5), 'clients fictifs', 'une vraie personne ne loue pas la voiture d''essai');
-- Un client fictif arrive
select th.run(); select th.as_user(th.u(2)); select th.check_true((select count(*) from public.vtc_open_requests()) = 1, 'un client fictif appelle'); select public.vtc_accept((select id from public.vtc_open_requests() limit 1)); reset role; select th.check_true((select sim_error from public.pay_config) is null and exists (select 1 from public.rental_bookings where owner_id = th.u(2)::uuid and status = 'demandee'), 'une demande de location aussi'); set role authenticated;
select th.expect_error('select public.space_close(''chauffeur_vtc'')', 'Terminez', 'course en cours : pas de fermeture'); select public.space_close('chauffeur_fret'); select th.check_true(not public.space_mine()->'open' ? 'chauffeur_fret', 'espace fermé'); select public.space_open('chauffeur_fret'); select th.check_true(public.space_mine()->'open' ? 'chauffeur_fret', 'et rouvert');
select th.as_user(th.u(1)); select th.check_true(not exists (select 1 from public.partner_board() where profile_id = th.u(2)::uuid), 'pas dans les dossiers à aider'); select public.pay_mode_set('ferme'); select th.as_user(th.u(3)); select th.expect_error('select public.space_open(''loueur'')', 'terminée', 'hors essai : fermé'); select th.as_user(th.u(1)); select public.pay_mode_set('essai');
-- Fin des comptes fictifs
reset role; update auth.users set email = replace(email, 'essai.transvia.invalid', 'essai.transvia.com') where email like '%@essai.transvia.invalid'; select th.run();
select th.check_true(not exists (select 1 from public.test_spaces) and not exists (select 1 from public.profile_roles where profile_id = th.u(2)::uuid) and not exists (select 1 from public.colis_couriers where profile_id = th.u(2)::uuid) and not exists (select 1 from public.vtc_vehicles where owner_id = th.u(2)::uuid and approved) and not exists (select 1 from public.rental_vehicles where owner_id = th.u(2)::uuid and status = 'publiee') and not exists (select 1 from public.fret_trucks where owner_id = th.u(2)::uuid) and not exists (select 1 from public.carpool_vehicles where owner_id = th.u(2)::uuid), 'tout est retiré');
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 27, 'visiteur : 27 fonctions, comme avant');
do $$ begin raise notice '=== LOT 57 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
