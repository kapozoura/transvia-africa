-- Tests réels du Lot 38 (lieu exact VTC).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000380' || n::text $$;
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
create function th.n(p_side text) returns bigint language sql security definer as $$ select count(*) from public.vtc_spots s where p_side is null or side = p_side $$;
create function th.ride() returns uuid language sql security definer as $$ select id from public.vtc_rides where ref = 'TVV-TEST0038' $$;
create function th.notes() returns bigint language sql security definer as $$ select count(*) from public.notifications where topic = 'point-vtc:' || th.ride() $$;
grant execute on all functions in schema th to anon, authenticated;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'point' || n || '@test.ci', jsonb_build_object('full_name', 'Point ' || n, 'phone', '+225072255888' || n) from generate_series(1, 4) n;
delete from public.vtc_spots;
insert into public.vtc_rides (ref, passenger_id, category, pickup, dropoff, distance_km, price_fcfa, pin) values ('TVV-TEST0038', th.u(1)::uuid, 'standard', 'Plateau', 'Cocody', 6.5, 2200, '1234');
-- Quartiers
select th.check_true((select bool_and(public.vtc_spot_ok(name, lat, lon)) from public.vtc_zones), 'chaque centre est dans son quartier');
select th.check_true(public.vtc_spot_ok('Plateau', 5.33, -4.02) and not public.vtc_spot_ok('Plateau', 5.42, -4.02) and not public.vtc_spot_ok('Yopougon', 48.85, 2.35) and not public.vtc_spot_ok('Inconnu', 5.33, -4.02), 'point voisin oui, Abobo ou Paris non');
select th.check_true(abs(public.vtc_crow_km(5.3197, -4.0161, 5.354, -3.987) - 5.0) < 0.1, 'distance juste');
-- Passager
set role authenticated; select th.as_user(th.u(1));
select public.vtc_spot_set(th.ride(), 'depart', 5.3211111, -4.0177777, '  portail   bleu ');
select th.check_true((select lat = 5.321111 and note = 'portail bleu' from public.vtc_spots_get(array[th.ride()])), 'point et repère enregistrés');
select public.vtc_spot_set(th.ride(), 'arrivee', null, null, 'Pharmacie');
select th.check_true((select count(*) = 2 from public.vtc_spots_get(array[th.ride()])), 'repère seul accepté');
select th.expect_error('select public.vtc_spot_set(th.ride(), ''depart'', 5.42, -4.02)', 'trop loin du quartier Plateau', 'point hors du quartier');
select th.expect_error('select public.vtc_spot_set(th.ride(), ''depart'', 5.42, null)', 'invalide', 'point incomplet');
select th.expect_error('select public.vtc_spot_set(th.ride(), ''milieu'', 5.32, -4.01)', 'invalide', 'côté inconnu');
select th.expect_error('select public.vtc_spot_set(th.ride(), null, 5.32, -4.01)', 'invalide', 'côté absent');
select th.expect_error('select public.vtc_spot_set(th.ride(), ''depart'', ''NaN''::float8, -4.01)', 'trop loin', 'valeur NaN');
select th.expect_error('select * from public.vtc_spots', 'permission denied', 'table fermée');
select public.vtc_spot_set(th.ride(), 'arrivee'); select th.check_true(th.n('arrivee') = 0, 'effacer un lieu');
select public.vtc_spot_set(th.ride(), 'arrivee', 5.355, -3.988, repeat('a', 400)); select th.check_true((select length(note) = 140 from public.vtc_spots_get(array[th.ride()]) where side = 'arrivee'), 'repère limité à 140 caractères');
select th.check_true(th.notes() = 0, 'pas de chauffeur : personne à prévenir');
-- Autres personnes
select th.as_user(th.u(2)); select th.check_true((select count(*) = 0 from public.vtc_spots_get(array[th.ride()])), 'un étranger ne voit rien');
select th.expect_error('select public.vtc_spot_set(th.ride(), ''depart'', 5.32, -4.01)', 'introuvable', 'un étranger ne change rien');
set role anon; select th.as_user(null); select th.expect_error('select * from public.vtc_spots_get(array[th.ride()])', 'permission denied', 'visiteur refusé');
-- Chauffeur
reset role; set session_replication_role = replica; update public.vtc_rides set driver_id = th.u(3)::uuid where id = th.ride(); set session_replication_role = origin;
set role authenticated; select th.as_user(th.u(3)); select th.check_true((select count(*) = 0 from public.vtc_spots_get(array[th.ride()])), 'pas visible tant que la course n''est pas prise');
reset role; set session_replication_role = replica; update public.vtc_rides set status = 'acceptee' where id = th.ride(); set session_replication_role = origin;
set role authenticated; select th.as_user(th.u(3)); select th.check_true((select count(*) = 2 from public.vtc_spots_get(array[th.ride()])), 'visible après acceptation');
select th.expect_error('select public.vtc_spot_set(th.ride(), ''depart'', 5.32, -4.01)', 'introuvable', 'le chauffeur ne change pas le lieu');
select th.as_user(th.u(1)); select public.vtc_spot_set(th.ride(), 'depart', 5.3211111, -4.0177777, 'portail bleu'); select th.check_true(th.notes() = 0, 'rien de changé : pas de notification');
select public.vtc_spot_set(th.ride(), 'depart', 5.322, -4.017, 'portail rouge'); select th.check_true(th.notes() = 1, 'changement : chauffeur prévenu');
reset role; set session_replication_role = replica; update public.vtc_rides set status = 'en_cours' where id = th.ride(); set session_replication_role = origin;
set role authenticated; select th.as_user(th.u(1)); select th.expect_error('select public.vtc_spot_set(th.ride(), ''depart'', 5.32, -4.01)', 'a démarré', 'départ figé en route');
select public.vtc_spot_set(th.ride(), 'arrivee', 5.353, -3.986, ''); select th.check_true(true, 'arrivée encore modifiable en route');
-- Fin
reset role; update public.vtc_rides set status = 'terminee' where id = th.ride(); select th.check_true(th.n(null) = 0, 'tout est effacé à la fin');
set role authenticated; select th.as_user(th.u(1)); select th.expect_error('select public.vtc_spot_set(th.ride(), ''depart'', 5.32, -4.01)', 'finie', 'course finie');
reset role; do $$ begin raise notice '=== LOT 38 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
