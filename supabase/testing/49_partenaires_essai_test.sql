-- Tests réels du Lot 55 (partenaires d'essai qui répondent seuls).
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
create or replace function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000550' || n::text $$;
-- 1 Fondateur, 2 et 3 vraies personnes, 4 à 7 comptes fictifs.
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'p' || n || case when n < 4 then '@test.ci' else '@essai.transvia.invalid' end, jsonb_build_object('full_name', 'Essai ' || n, 'phone', '+225072255000' || n) from generate_series(1, 7) n;
select th.go('update public.profiles set staff_role = null'); select th.go('update public.profiles set staff_role = ''fondateur'' where id = th.u(1)::uuid');
select th.go('update public.vtc_drivers set online = false'); select th.go('update public.vtc_rides set status = ''expiree'' where status = ''demande'''); select th.go('update public.pay_config set mode = ''essai'', sim = true, sim_error = null, sim_done = 0');
select th.go('insert into public.wallets (profile_id, balance_fcfa) select th.u(n)::uuid, 500000 from generate_series(1, 7) n on conflict (profile_id) do update set balance_fcfa = 500000');
select th.go('insert into public.profile_roles (profile_id, role, status) values (th.u(3)::uuid, ''chauffeur_vtc'', ''actif''), (th.u(4)::uuid, ''chauffeur_vtc'', ''actif'')');
select th.go('insert into public.vtc_vehicles (id, owner_id, plate, model, category, approved) values (th.u(4)::uuid, th.u(4)::uuid, ''ES-900-SI'', ''Toyota'', ''premium'', true), (th.u(3)::uuid, th.u(3)::uuid, ''VR-900-SI'', ''Toyota'', ''premium'', true)');
select th.go('insert into public.vtc_drivers (profile_id, vehicle_id, online, zone) values (th.u(4)::uuid, th.u(4)::uuid, true, ''Cocody'')');
create function th.run(p interval default '0') returns int language plpgsql security definer as $$ declare n int; s text := current_setting('request.jwt.claim.sub', true); begin
  set local session_replication_role = replica; update public.vtc_rides set created_at = created_at - p, updated_at = updated_at - p where status not in ('terminee', 'expiree'); set local session_replication_role = origin;
  n := public.sim_run(); perform set_config('request.jwt.claims', '', true); perform set_config('request.jwt.claim.sub', s, false); return n; end $$;
grant execute on function th.run(interval) to authenticated;
create function th.ride(n int) returns text language sql security definer as $$ select status || coalesce('/' || right(driver_id::text, 1), '') from public.vtc_rides where passenger_id = th.u(n)::uuid order by created_at desc limit 1 $$; grant execute on function th.ride(int) to authenticated;

set role anon; select th.as_user(null); select th.expect_error('select public.sim_run()', 'permission denied', 'visiteur : ne lance rien'); select th.expect_error('select public.sim_set(true)', 'permission denied', 'visiteur : pas de réglage');
set role authenticated; select th.as_user(th.u(2));
select th.expect_error('select public.sim_run()', 'permission denied', 'client : ne lance rien'); select th.expect_error(format('select public.sim_as(%L)', th.u(1)), 'permission denied', 'personne ne peut agir à la place d''un autre'); select th.expect_error('select * from public.sim_todo(array[]::uuid[])', 'permission denied', 'codes et tâches invisibles'); select th.expect_error('select public.sim_ids()', 'permission denied', 'liste fermée'); select th.expect_error('select public.sim_state()', '', 'état : réservé à l''équipe'); select th.expect_error('select public.sim_set(false)', '', 'coupure : réservée au Fondateur');
-- Une course complète, sans aide
select public.vtc_book('Cocody', 'Plateau', 'premium'); select th.run(); select th.check_true(th.ride(2) = 'demande', 'rien avant vingt secondes');
select th.run('30 seconds'); select th.check_true(th.ride(2) = 'acceptee/4', 'chauffeur d''essai trouvé'); select th.run('2 minutes'); select th.check_true(th.ride(2) = 'arrivee/4', 'il est arrivé');
select th.check_true(exists (select 1 from public.vtc_where((select id from public.vtc_rides where passenger_id = th.u(2)::uuid limit 1))), 'la voiture se voit sur la carte'); select th.run('1 minute'); select th.check_true(th.ride(2) = 'en_cours/4', 'parti avec le bon code'); select th.run('5 minutes'); select th.check_true(th.ride(2) = 'terminee/4', 'course terminée et payée');
reset role; select th.check_true((select driver_net_fcfa + commission_fcfa = price_fcfa from public.vtc_rides where passenger_id = th.u(2)::uuid) and (select count(*) from public.vtc_messages where driver_id = th.u(4)::uuid) >= 1 and (select sim_error is null and sim_done >= 4 from public.pay_config), 'argent partagé comme d''habitude, message envoyé, aucun refus');
-- Vraies personnes d'abord, comptes fictifs jamais entre eux
set role authenticated; select th.as_user(th.u(5)); select public.vtc_book('Cocody', 'Plateau', 'premium'); select th.run('1 minute'); select th.check_true(th.ride(5) = 'demande', 'un compte fictif ne sert pas un compte fictif'); select public.vtc_cancel_ride((select id from public.vtc_rides where passenger_id = th.u(5)::uuid));
select th.as_user(th.u(3)); select public.vtc_set_online(true, th.u(3)::uuid, 'Cocody'); select th.as_user(th.u(2)); select public.vtc_book('Cocody', 'Plateau', 'premium'); select th.run('1 minute'); select th.check_true(th.ride(2) = 'demande', 'un vrai chauffeur en ligne garde trois minutes d''avance');
select th.run('3 minutes'); select th.check_true(th.ride(2) = 'acceptee/4', 'puis le chauffeur d''essai répond'); select public.vtc_cancel_ride((select id from public.vtc_rides where passenger_id = th.u(2)::uuid and status = 'acceptee'));
-- Un vrai chauffeur reçoit un client d'essai et son code
select th.run(); reset role; create temp table ro as select id, pin, passenger_id from public.vtc_rides where status = 'demande' and scheduled_at is null and category = 'premium'; grant select on ro to authenticated; select th.check_true((select count(*) from ro) = 1 and (select passenger_id = any(public.sim_ids()) from ro), 'un client d''essai l''appelle'); select th.run(); select th.check_true((select count(*) from public.vtc_rides where status = 'demande' and scheduled_at is null and category = 'premium') = 1, 'un seul à la fois');
set role authenticated; select th.as_user(th.u(3)); select public.vtc_accept((select id from ro)); select public.vtc_arrive((select id from ro)); select th.run(); select th.run(); reset role; select th.check_true((select count(*) = 1 and bool_and(profile_id = th.u(3)::uuid) and bool_and(title = 'Client d''essai : son code est ' || (select pin from ro)) from public.notifications where topic like 'code-essai:%'), 'code donné une seule fois, au bon chauffeur'); set role authenticated;
-- Coupures
select th.as_user(th.u(1)); select public.sim_set(false); select th.check_true(not (public.sim_state()->>'on')::boolean, 'coupé par le Fondateur'); select th.as_user(th.u(2)); select public.vtc_book('Cocody', 'Plateau', 'premium'); select th.check_true(th.run('4 minutes') = 0 and th.ride(2) = 'demande', 'coupé : plus rien');
select th.as_user(th.u(1)); select public.sim_set(true); select public.pay_mode_set('ferme'); select th.check_true(th.run() = 0, 'paiements fermés : plus rien'); select public.pay_mode_set('essai'); reset role; select th.go('update public.pay_config set mode = ''reel'''); select th.check_true(th.run() = 0, 'vrais paiements : plus jamais'); select th.go('update public.pay_config set mode = ''essai''');
update auth.users set email = replace(email, 'essai.transvia.invalid', 'essai.transvia.com') where email like '%@essai.transvia.invalid'; select th.check_true(cardinality(public.sim_ids()) = 0 and th.run() = 0, 'comptes fictifs effacés : plus rien'); select th.go('update public.vtc_rides set status = ''expiree'' where status = ''demande''');
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 27, 'visiteur : 27 fonctions, comme avant');
do $$ begin raise notice '=== LOT 55 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
