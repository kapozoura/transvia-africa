-- Tests réels du Lot 39 (chauffeur en direct).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000390' || n::text $$;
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
create function th.n() returns bigint language sql security definer as $$ select count(*) from public.vtc_live $$;
create function th.ride() returns uuid language sql security definer as $$ select id from public.vtc_rides where ref = 'TVV-TEST0039' $$;
create function th.near() returns bigint language sql security definer as $$ select count(*) from public.notifications where topic = 'proche-vtc:' || th.ride() $$;
create function th.set_ride(p text) returns void language plpgsql security definer as $$ begin execute 'alter table public.vtc_rides disable trigger user'; execute 'update public.vtc_rides set ' || p || ' where ref = ''TVV-TEST0039'''; execute 'alter table public.vtc_rides enable trigger user'; end $$;
create function th.old(p interval) returns void language sql security definer as $$ update public.vtc_live set at = now() - p $$;
grant execute on all functions in schema th to anon, authenticated;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'direct' || n || '@test.ci', jsonb_build_object('full_name', 'Direct ' || n, 'phone', '+225072255999' || n) from generate_series(1, 4) n;
delete from public.vtc_live;
insert into public.vtc_rides (ref, passenger_id, category, pickup, dropoff, distance_km, price_fcfa, pin) values ('TVV-TEST0039', th.u(1)::uuid, 'standard', 'Plateau', 'Cocody', 6.5, 2200, '1234');
insert into public.vtc_spots (ride_id, side, lat, lon) values (th.ride(), 'depart', 5.32, -4.016);
insert into public.sec_shares (profile_id, service, object_id, token, expires_at) values (th.u(1)::uuid, 'vtc', th.ride(), 'jeton-direct-0039-abcdefghijkl', now() + interval '1 day');
set role authenticated; select th.as_user(th.u(2));
select th.check_true(not public.vtc_here(th.ride(), 5.36, -4.02), 'pas de course à lui : rien n''est gardé');
reset role; select th.set_ride(format('driver_id = %L, status = ''acceptee'', launched = false', th.u(2)));
set role authenticated; select th.as_user(th.u(2)); select th.check_true(not public.vtc_here(th.ride(), 5.36, -4.02), 'course programmée pas commencée : rien');
reset role; select th.set_ride('launched = true');
set role authenticated; select th.as_user(th.u(2)); select th.check_true(public.vtc_here(th.ride(), 5.3600001, -4.02, 12.7), 'position envoyée');
select th.check_true((select count(*) = 0 from public.vtc_where(th.ride())), 'le chauffeur ne relit pas sa position');
select th.expect_error('select public.vtc_here(th.ride(), 95, 0)', 'invalide', 'latitude impossible'); select th.expect_error('select public.vtc_here(th.ride(), ''NaN'', 0)', 'invalide', 'NaN'); select th.expect_error('select public.vtc_here(th.ride(), null, 0)', 'invalide', 'vide');
select th.expect_error('select * from public.vtc_live', 'permission denied', 'table fermée');
select public.vtc_here(th.ride(), 5.30, -4.02); select th.as_user(th.u(1));
select th.check_true((select lat = 5.36 and accuracy_m = 13 and age_s < 5 from public.vtc_where(th.ride())), 'le client voit ; envois trop rapprochés ignorés');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 0 from public.vtc_where(th.ride())), 'un étranger ne voit rien'); select th.check_true(not public.vtc_here(th.ride(), 5.36, -4.02), 'ni n''envoie');
set role anon; select th.as_user(null); select th.expect_error('select * from public.vtc_where(th.ride())', 'permission denied', 'visiteur refusé');
select th.check_true((select count(*) = 0 from public.vtc_where_shared('jeton-direct-0039-abcdefghijkl')), 'proche : pas avant que le client soit à bord');
-- Tout près
reset role; select th.check_true(th.near() = 0, 'pas encore tout près'); select th.old('10 seconds');
set role authenticated; select th.as_user(th.u(2)); select public.vtc_here(th.ride(), 5.3215, -4.017, 900); select th.check_true(th.near() = 0, 'position trop imprécise : on n''annonce rien');
reset role; select th.old('10 seconds'); set role authenticated; select th.as_user(th.u(2)); select public.vtc_here(th.ride(), 5.3215, -4.017, 10); select th.check_true(th.near() = 1, 'client prévenu à moins de 500 m');
reset role; delete from public.notifications where topic like 'proche-vtc:%'; select th.old('10 seconds'); set role authenticated; select th.as_user(th.u(2)); select public.vtc_here(th.ride(), 5.3205, -4.0165, 10); select th.check_true(th.near() = 0, 'une seule fois');
-- À bord
reset role; select th.set_ride('status = ''en_cours'''); set role anon; select th.as_user(null);
select th.check_true((select count(*) = 1 from public.vtc_where_shared('jeton-direct-0039-abcdefghijkl')), 'proche : voit pendant la course'); select th.check_true((select count(*) = 0 from public.vtc_where_shared('faux')) and (select count(*) = 0 from public.vtc_where_shared(null)), 'faux lien : rien');
reset role; update public.sec_shares set expires_at = now() - interval '1 minute' where object_id = th.ride(); set role anon; select th.check_true((select count(*) = 0 from public.vtc_where_shared('jeton-direct-0039-abcdefghijkl')), 'partage arrêté : rien');
reset role; select th.old('16 minutes'); set role authenticated; select th.as_user(th.u(1)); select th.check_true((select count(*) = 0 from public.vtc_where(th.ride())), 'position trop vieille : cachée');
-- Arrêt et fin
select th.as_user(th.u(3)); select public.vtc_here_stop(th.ride()); select th.check_true(th.n() = 1, 'un autre n''arrête pas'); select th.as_user(th.u(2)); select public.vtc_here_stop(th.ride()); select th.check_true(th.n() = 0, 'le chauffeur arrête quand il veut');
select public.vtc_here(th.ride(), 5.33, -4.0); reset role; update public.vtc_rides set status = 'terminee' where id = th.ride(); select th.check_true(th.n() = 0, 'effacée à la fin');
select th.set_ride('status = ''acceptee'''); set role authenticated; select th.as_user(th.u(2)); select public.vtc_here(th.ride(), 5.33, -4.0); reset role; update public.vtc_rides set status = 'demande', driver_id = null where id = th.ride(); select th.check_true(th.n() = 0, 'effacée si le chauffeur se désiste');
select th.check_true((select count(*) = 20 from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 'visiteurs : une seule fonction de plus');
do $$ begin raise notice '=== LOT 39 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
