-- Tests réels du Lot 40 (lieux colis et covoiturage).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000400' || n::text $$;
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
create function th.leg(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004100' || lpad(n::text, 2, '0'))::uuid $$;
create function th.trip(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004200' || lpad(n::text, 2, '0'))::uuid $$;
grant execute on all functions in schema th to anon, authenticated;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'lieu' || n || '@test.ci', jsonb_build_object('full_name', 'Lieu ' || n, 'phone', '+225072266000' || n) from generate_series(1, 5) n;
delete from public.place_points;
select th.check_true((select count(*) = 20 and bool_and(lat is not null and lon is not null) from public.cities), 'toutes les villes ont un centre');
-- 1 expéditeur, 2 coursier, 3 étranger, 4 conducteur, 5 passager
set session_replication_role = replica;
insert into public.colis_parcels (id, ref, sender_id, departure_id, recipient_name, recipient_phone, weight_kg, size, service, tier, declared_value_fcfa, transport_fcfa, insurance_fcfa, total_fcfa, otp, group_id)
  select th.leg(50 + n), 'TVC-LIEU' || n, th.u(1)::uuid, gen_random_uuid(), 'Dest', '+2250700000000', 2, 'petit', 'standard', 'standard', 1000, 1000, 0, 1000, '123456', case when n < 3 then th.leg(90) end from generate_series(1, 3) n;
insert into public.colis_legs (id, parcel_id, kind, city, zone, address, contact_name, contact_phone, fee_fcfa, status) select th.leg(n), th.leg(50 + n), 'livraison', 'Bouaké', 'Centre', 'Rue 12', 'A', '+2250700000000', 1000, 'disponible' from generate_series(1, 3) n;
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa, meeting_point, series_id, stops) select th.trip(n), th.u(4)::uuid, 'Abidjan', 'Korhogo', now() + n * interval '1 day', 3, 6000, case when n = 3 then 'Autre lieu' else 'Station Total' end, th.trip(90), '{Bouaké}' from generate_series(1, 3) n;
insert into public.carpool_bookings (id, trip_id, passenger_id, seats, amount_fcfa, status, from_city) values (th.trip(50), th.trip(1), th.u(5)::uuid, 1, 6000, 'confirmee', null), (th.trip(51), th.trip(1), th.u(3)::uuid, 1, 3000, 'confirmee', 'Bouaké');
set session_replication_role = origin;
-- Colis
set role authenticated; select th.as_user(th.u(1));
select th.check_true(public.point_set_leg(th.leg(1), 7.695, -5.035) = 2 and th.n('public.place_points') = 2, 'même envoi, même adresse : deux colis d''un coup');
select th.expect_error('select public.point_set_leg(th.leg(1), 5.34, -4.02)', 'ville : Bouaké', 'autre ville'); select th.expect_error('select public.point_set_leg(th.leg(1), 7.7, null)', 'invalide', 'point incomplet'); select th.expect_error('select public.point_set_leg(th.leg(1), ''NaN'', 0)', 'trop loin', 'NaN');
select th.expect_error('select * from public.place_points', 'permission denied', 'table fermée');
select th.check_true((select count(*) = 2 from public.points_get(array[th.leg(1), th.leg(2), th.leg(3)])), 'l''expéditeur voit');
select th.as_user(th.u(3)); select th.expect_error('select public.point_set_leg(th.leg(1), 7.69, -5.03)', 'introuvable', 'étranger : ne change rien'); select th.check_true((select count(*) = 0 from public.points_get(array[th.leg(1)])), 'étranger : ne voit rien');
set role anon; select th.as_user(null); select th.expect_error('select * from public.points_get()', 'permission denied', 'visiteur refusé'); reset role;
set session_replication_role = replica; update public.colis_legs set courier_id = th.u(2)::uuid where id = th.leg(1); set session_replication_role = origin;
set role authenticated; select th.as_user(th.u(2)); select th.check_true((select count(*) = 0 from public.points_get(array[th.leg(1)])), 'coursier : pas avant la mission'); reset role;
set session_replication_role = replica; update public.colis_legs set status = 'prise' where id = th.leg(1); set session_replication_role = origin;
set role authenticated; select th.as_user(th.u(2)); select th.check_true((select lat = 7.695 from public.points_get(array[th.leg(1)])), 'coursier : voit pendant la mission');
select th.as_user(th.u(1)); select public.point_set_leg(th.leg(1), 7.695, -5.035); select th.check_true(th.n('public.notifications where topic like ''lieu:%''') = 0, 'inchangé : pas de notification');
select public.point_set_leg(th.leg(1), 7.7, -5.04); select th.check_true(th.n('public.notifications where topic like ''lieu:%''') = 1, 'changé : coursier prévenu'); reset role;
update public.colis_legs set address = 'Rue 13' where id = th.leg(2); select th.check_true(th.n('public.place_points') = 1, 'adresse changée : ancien point effacé');
update public.colis_legs set status = 'terminee' where id = th.leg(1); select th.check_true(th.n('public.place_points') = 0, 'livré : effacé');
set role authenticated; select th.as_user(th.u(1)); select th.expect_error('select public.point_set_leg(th.leg(1), 7.69, -5.03)', 'fini', 'livré : figé'); select public.point_set_leg(th.leg(3), 7.69, -5.03); select public.point_set_leg(th.leg(3)); select th.check_true(th.n('public.place_points') = 0, 'effacer');
-- Covoiturage
select th.as_user(th.u(5)); select th.expect_error('select public.point_set_trip(th.trip(1), 5.34, -4.02)', 'introuvable', 'seul le conducteur place le point');
select th.as_user(th.u(4)); select th.check_true(public.point_set_trip(th.trip(1), 5.34, -4.02, true) = 2, 'trajet régulier : seulement les dates au même rendez-vous');
select th.expect_error('select public.point_set_trip(th.trip(1), 9.45, -5.63)', 'ville : Abidjan', 'autre ville');
select th.check_true(th.n('public.notifications where topic like ''rendez-vous:%''') = 1, 'seul le passager qui monte au départ est prévenu');
select th.as_user(th.u(5)); select th.check_true((select count(*) = 1 from public.points_get('{}', array[th.trip(1), th.trip(2)])), 'le passager voit son trajet seulement');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 0 from public.points_get('{}', array[th.trip(1)])), 'montée à une étape : pas ce point');
reset role; set session_replication_role = replica; update public.carpool_bookings set status = 'annulee_passager' where id = th.trip(50); set session_replication_role = origin;
set role authenticated; select th.as_user(th.u(5)); select th.check_true((select count(*) = 0 from public.points_get('{}', array[th.trip(1)])), 'réservation annulée : ne voit plus'); reset role;
alter table public.carpool_trips disable trigger user; alter table public.carpool_trips enable trigger points_forget;
update public.carpool_trips set meeting_point = 'Gare de Bassam' where id = th.trip(1); select th.check_true(th.n('public.place_points') = 1, 'rendez-vous changé : ancien point effacé');
update public.carpool_trips set status = 'annule' where id = th.trip(2); select th.check_true(th.n('public.place_points') = 0, 'trajet annulé : effacé'); alter table public.carpool_trips enable trigger user;
do $$ begin raise notice '=== LOT 40 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
