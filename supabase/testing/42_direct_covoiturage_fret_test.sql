-- Tests réels du Lot 46 (covoiturage et fret en direct).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000460' || n::text $$;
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
create function th.leg(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004630' || lpad(n::text, 2, '0'))::uuid $$;
create function th.trip(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004620' || lpad(n::text, 2, '0'))::uuid $$;
create function th.tok(n int) returns text language sql security definer as $$ select place_token from public.colis_legs where id = th.leg(n) $$;
grant execute on all functions in schema th to anon, authenticated;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'direct46' || n || '@test.ci', jsonb_build_object('full_name', 'Route ' || n, 'phone', '+225072288000' || n) from generate_series(1, 9) n;
delete from public.live_spots; delete from public.place_points;
create function th.old(p interval) returns void language sql security definer as $$ update public.live_spots set at = now() - p $$;
create function th.near() returns bigint language sql security definer as $$ select count(*) from public.notifications where topic like 'proche-covoiturage:%' $$;
create function th.go(p text) returns void language plpgsql security definer as $$ begin set local session_replication_role = replica; execute p; set local session_replication_role = origin; end $$;
grant execute on function th.old(interval), th.near() to authenticated, anon;
-- Covoiturage : 1 conducteur ; 2 monte à Abidjan ; 3 monte à Yamoussoukro ; 4 en attente ; 5 étranger. Fret : 6 chauffeur ; 7 et 8 clients du même camion ; 9 client d'un autre camion.
set session_replication_role = replica;
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa, stops, meeting_point) values
  (th.trip(1), th.u(1)::uuid, 'Abidjan', 'Bouaké', now() + interval '3 hours', 4, 5000, '{Yamoussoukro}', 'Station Shell'), (th.trip(2), th.u(1)::uuid, 'Bouaké', 'Abidjan', now() + interval '3 days', 4, 5000, '{}', 'Gare');
insert into public.carpool_bookings (id, trip_id, passenger_id, seats, amount_fcfa, status, from_city, to_city) values
  (th.trip(12), th.trip(1), th.u(2)::uuid, 1, 5000, 'confirmee', null, null), (th.trip(13), th.trip(1), th.u(3)::uuid, 1, 3000, 'confirmee', 'Yamoussoukro', 'Bouaké'), (th.trip(14), th.trip(1), th.u(4)::uuid, 1, 5000, 'en_attente', null, null);
insert into public.place_points (trip_id, lat, lon) values (th.trip(1), 5.35, -4.02);
insert into public.sec_shares (profile_id, service, object_id, token, expires_at) values (th.u(2)::uuid, 'covoiturage', th.trip(12), 'jeton-covoit-0046-abcdefghijk', now() + interval '2 days');
insert into public.fret_missions (id, ref, shipper_id, payer_id, driver_id, carrier_id, truck_id, origin, destination, pickup_address, delivery_address, pickup_date, cargo_type, truck_type, description, weight_kg, volume_m3, recipient_name, recipient_phone, km, price_fcfa, quote_fcfa, otp, status)
  select th.leg(n), 'TVF-DIR' || n, th.u(6 + n)::uuid, th.u(6 + n)::uuid, th.u(6)::uuid, th.u(6)::uuid, th.leg(case when n = 3 then 72 else 71 end), 'Abidjan', 'Bouaké', 'Zone 4', 'Zone 5', current_date, 'btp', 'semi', 'Ciment', 1000, 5, 'Dest', '+2250700000000', 350, 100000, 100000, '123456', 'acceptee' from generate_series(1, 3) n;
set session_replication_role = origin;
-- Covoiturage : avant l'heure
set role authenticated; select th.as_user(th.u(1)); select th.check_true(not public.live_here('covoiturage', th.trip(1), 5.4, -4.05) and not public.live_here('covoiturage', th.trip(2), 5.4, -4.05), 'plus de 2 h avant le départ : rien');
reset role; select th.go(format('update public.carpool_trips set departs_at = now() + interval ''1 hour'' where id = %L', th.trip(1)));
set role authenticated; select th.as_user(th.u(5)); select th.check_true(not public.live_here('covoiturage', th.trip(1), 5.4, -4.05), 'un autre que le conducteur n''envoie rien');
select th.as_user(th.u(1)); select th.check_true(public.live_here('covoiturage', th.trip(1), 5.4, -4.05, 14), 'le conducteur montre sa position'); select th.check_true((select count(*) = 0 from public.live_where('covoiturage', th.trip(12))), 'il ne la relit pas');
select th.as_user(th.u(2)); select th.check_true((select lat = 5.4 and accuracy_m = 14 from public.live_where('covoiturage', th.trip(12))), 'passager confirmé : voit le conducteur approcher'); select th.check_true((select count(*) = 0 from public.live_where('covoiturage', th.trip(13))) and (select count(*) = 0 from public.live_where('covoiturage', th.trip(1))), 'pas avec la réservation d''un autre, ni le numéro du trajet');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 1 from public.live_where('covoiturage', th.trip(13))), 'passager d''une étape : voit aussi'); select th.as_user(th.u(4)); select th.check_true((select count(*) = 0 from public.live_where('covoiturage', th.trip(14))), 'demande pas encore acceptée : rien');
set role anon; select th.as_user(null); select th.check_true((select count(*) = 0 from public.live_where_shared('covoiturage', 'jeton-covoit-0046-abcdefghijk')), 'proche : rien avant que le passager soit à bord');
select th.expect_error('select * from public.live_where(''covoiturage'', th.trip(12))', 'permission denied', 'visiteur refusé'); select th.expect_error('select public.live_booking_sees(null, null, now())', 'permission denied', 'règle interne fermée');
-- Tout près du point de rencontre
reset role; select th.old('10 seconds'); set role authenticated; select th.as_user(th.u(1)); select public.live_here('covoiturage', th.trip(1), 5.351, -4.021, 900); select th.check_true(th.near() = 0, 'position imprécise : on n''annonce rien');
reset role; select th.old('10 seconds'); set role authenticated; select public.live_here('covoiturage', th.trip(1), 5.351, -4.021, 10); select th.check_true(th.near() = 1 and th.n('public.notifications where topic = ''proche-covoiturage:' || th.trip(12) || '''') = 1, 'seul le passager de ce point de rencontre est prévenu');
select public.live_stop(th.trip(1)); select public.live_here('covoiturage', th.trip(1), 5.351, -4.021, 10); select th.check_true(th.near() = 1, 'pas deux fois');
-- Parti
reset role; select th.go(format('update public.carpool_trips set departs_at = now() - interval ''61 minutes'' where id = %L', th.trip(1))); set role authenticated; select th.as_user(th.u(2)); select th.check_true((select count(*) = 0 from public.live_where('covoiturage', th.trip(12))), 'passager resté sur place : ne voit plus 1 h après le départ');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 1 from public.live_where('covoiturage', th.trip(13))), 'passager de l''étape suivante : voit encore');
reset role; select th.go(format('update public.carpool_bookings set boarded_at = now() where id = %L', th.trip(12))); select th.old('40 minutes'); set role authenticated; select th.as_user(th.u(2)); select th.check_true((select count(*) = 1 from public.live_where('covoiturage', th.trip(12))), 'à bord : voit, même après 40 minutes sans réseau');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 0 from public.live_where('covoiturage', th.trip(13))), 'en attente à l''étape : position de 40 minutes cachée');
set role anon; select th.as_user(null); select th.check_true((select count(*) = 1 from public.live_where_shared('covoiturage', 'jeton-covoit-0046-abcdefghijk')) and (select count(*) = 0 from public.live_where_shared('autocar', 'jeton-covoit-0046-abcdefghijk')) and (select count(*) = 0 from public.live_where_shared('covoiturage', 'faux')), 'proche : voit quand le passager est à bord');
reset role; update public.sec_shares set expires_at = now() - interval '1 minute' where object_id = th.trip(12); set role anon; select th.check_true((select count(*) = 0 from public.live_where_shared('covoiturage', 'jeton-covoit-0046-abcdefghijk')), 'partage arrêté : rien');
reset role; alter table public.carpool_trips disable trigger user; alter table public.carpool_trips enable trigger live_forget; update public.carpool_trips set status = 'termine' where id = th.trip(1); alter table public.carpool_trips enable trigger user; select th.check_true(th.n('public.live_spots') = 0, 'effacée à la fin du trajet');
set role authenticated; select th.as_user(th.u(1)); select th.check_true(not public.live_here('covoiturage', th.trip(1), 5.4, -4.05), 'trajet fini : la page s''arrête');
-- Fret
select th.as_user(th.u(6)); select th.check_true(not public.live_here('fret', th.leg(1), 6.1, -5), 'marchandise pas encore chargée : rien');
reset role; select th.go('update public.fret_missions set status = ''en_cours'' where ref like ''TVF-DIR%'''); set role authenticated; select th.as_user(th.u(7)); select th.check_true(not public.live_here('fret', th.leg(1), 6.1, -5), 'le client n''envoie rien');
select th.as_user(th.u(6)); select th.check_true(public.live_here('fret', th.leg(1), 6.1, -5, 25), 'le chauffeur montre le camion');
select th.as_user(th.u(7)); select th.check_true((select lat = 6.1 from public.live_where('fret', th.leg(1))), 'le client voit'); select th.as_user(th.u(8)); select th.check_true((select count(*) = 1 from public.live_where('fret', th.leg(2))) and (select count(*) = 0 from public.live_where('fret', th.leg(1))), 'l''autre client du même camion aussi, avec sa mission seulement');
select th.as_user(th.u(9)); select th.check_true((select count(*) = 0 from public.live_where('fret', th.leg(3))), 'client d''un autre camion : rien');
set role anon; select th.as_user(null); select th.check_true((select count(*) = 0 from public.live_where_shared('fret', 'TVF-DIR1')) and (select count(*) = 0 from public.live_where_shared('fret', null)), 'code de suivi public : jamais la position');
reset role; alter table public.fret_missions disable trigger user; alter table public.fret_missions enable trigger live_forget; update public.fret_missions set status = 'livree' where id = th.leg(1); alter table public.fret_missions enable trigger user; select th.check_true(th.n('public.live_spots') = 0, 'effacée à la livraison');
set role authenticated; select th.as_user(th.u(6)); select th.check_true(not public.live_here('fret', th.leg(1), 6.1, -5) and public.live_here('fret', th.leg(2), 6.2, -5), 'livré : la suite passe à l''autre client'); select th.as_user(th.u(8)); select th.check_true((select lat = 6.2 from public.live_where('fret', th.leg(2))), 'qui voit toujours');
reset role; insert into public.live_spots (owner_id, leg_id, trip_id, lat, lon) select th.u(5)::uuid, null, null, 5, -4 where false; select th.expect_error(format('insert into public.live_spots (owner_id, lat, lon) values (%L, 5, -4)', th.u(5)), 'live_spots_check', 'une position a toujours une seule mission');
select th.check_true((select count(*) = 23 from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 'visiteurs : aucune fonction de plus');
do $$ begin raise notice '=== LOT 46 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
