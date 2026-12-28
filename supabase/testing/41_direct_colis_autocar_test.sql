-- Tests réels du Lot 45 (coursier et autocar en direct).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000450' || n::text $$;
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
create function th.leg(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004530' || lpad(n::text, 2, '0'))::uuid $$;
create function th.trip(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004520' || lpad(n::text, 2, '0'))::uuid $$;
create function th.tok(n int) returns text language sql security definer as $$ select place_token from public.colis_legs where id = th.leg(n) $$;
grant execute on all functions in schema th to anon, authenticated;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'direct45' || n || '@test.ci', jsonb_build_object('full_name', 'Suivi ' || n, 'phone', '+225072299000' || n) from generate_series(1, 6) n;
delete from public.live_spots; delete from public.place_points;
create function th.old(p interval) returns void language sql security definer as $$ update public.live_spots set at = now() - p $$;
grant execute on function th.old(interval) to authenticated, anon;
-- 1 expéditeur, 2 coursier, 3 étranger, 4 chauffeur, 5 voyageur à bord, 6 voyageur pas monté.
-- Trajets : 1 et 2 même envoi même adresse (livraison) ; 3 autre client ; 4 collecte ; 5 point relais ; 6 livraison pas encore en main.
set session_replication_role = replica;
insert into public.colis_parcels (id, ref, sender_id, departure_id, recipient_name, recipient_phone, weight_kg, size, service, tier, declared_value_fcfa, transport_fcfa, insurance_fcfa, total_fcfa, otp, group_id)
  select th.leg(50 + n), 'TVC-DIRE' || n, case when n = 3 then th.u(3) else th.u(1) end::uuid, gen_random_uuid(), 'Dest', '+2250700000000', 2, 'petit', 'standard', 'standard', 1000, 1000, 0, 1000, '123456', case when n < 3 then th.leg(90) end from generate_series(1, 6) n;
insert into public.colis_legs (id, parcel_id, kind, city, zone, address, contact_name, contact_phone, fee_fcfa, status, courier_id, relay_id)
  select th.leg(n), th.leg(50 + n), case when n = 4 then 'collecte' else 'livraison' end, 'Bouaké', 'Centre', case when n < 3 then 'Rue 12' else 'Rue ' || n end, 'Koffi Privé', '+2250700000000', 1000, case when n in (4, 6) then 'prise' else 'recupere' end, th.u(2)::uuid, case when n = 5 then gen_random_uuid() end from generate_series(1, 6) n;
insert into public.place_points (leg_id, lat, lon) values (th.leg(1), 7.69, -5.03);
insert into public.bus_departures (id, company_id, vehicle_id, driver_id, origin, destination, departs_at, arrives_at, price_fcfa, status) values (th.trip(1), gen_random_uuid(), gen_random_uuid(), th.u(4)::uuid, 'Abidjan', 'Bouaké', now() - interval '1 hour', now() + interval '4 hours', 5000, 'programme');
insert into public.bus_bookings (id, ref, departure_id, passenger_id, status, total_fcfa) values (th.trip(11), 'TVB-DIRE45', th.trip(1), th.u(5)::uuid, 'embarque', 5000), (th.trip(12), 'TVB-DIRE46', th.trip(1), th.u(6)::uuid, 'confirme', 5000);
insert into public.sec_shares (profile_id, service, object_id, token, expires_at) values (th.u(5)::uuid, 'autocar', th.trip(11), 'jeton-bus-0045-abcdefghijklmn', now() + interval '1 day'), (th.u(6)::uuid, 'autocar', th.trip(12), 'jeton-bus-0046-abcdefghijklmn', now() + interval '1 day');
set session_replication_role = origin;
-- Colis
set role authenticated; select th.as_user(th.u(3)); select th.check_true(not public.live_here('colis', th.leg(1), 7.7, -5.05), 'un autre que le coursier n''envoie rien');
select th.as_user(th.u(2)); select th.check_true(not public.live_here('colis', th.leg(5), 7.7, -5.05) and not public.live_here('colis', th.leg(6), 7.7, -5.05) and not public.live_here('vtc', th.leg(1), 7.7, -5.05) and not public.live_here('colis', null, 7.7, -5.05), 'point relais, colis pas encore en main, genre inconnu : rien');
select th.expect_error('select public.live_here(''colis'', th.leg(1), ''NaN'', 0)', 'invalide', 'NaN'); select th.expect_error('select public.live_here(''colis'', th.leg(1), 95, 0)', 'invalide', 'latitude impossible'); select th.expect_error('select * from public.live_spots', 'permission denied', 'table fermée');
select th.check_true(public.live_here('colis', th.leg(1), 7.72, -5.05, 12.4), 'le coursier montre sa position');
select th.check_true((select count(*) = 0 from public.live_where('colis', th.leg(1))), 'le coursier ne la relit pas');
select th.as_user(th.u(1)); select th.check_true((select lat = 7.72 and accuracy_m = 12 from public.live_where('colis', th.leg(1))) and (select count(*) = 1 from public.live_where('colis', th.leg(2))), 'l''expéditeur voit, pour les deux colis du même envoi');
select th.check_true((select count(*) = 0 from public.live_where('colis', th.leg(4))) and (select count(*) = 0 from public.live_where('colis', th.leg(6))) and (select count(*) = 0 from public.live_where('autocar', th.leg(1))), 'pas pour ses autres trajets');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 0 from public.live_where('colis', th.leg(1))) and (select count(*) = 0 from public.live_where('colis', th.leg(3))), 'un autre client du même coursier ne voit rien');
set role anon; select th.as_user(null); select th.check_true((select count(*) = 1 from public.live_where_shared('colis', th.tok(1))) and (select count(*) = 1 from public.live_where_shared('colis', th.tok(2))), 'le destinataire voit avec son lien');
select th.check_true((select count(*) = 0 from public.live_where_shared('colis', th.tok(3))) and (select count(*) = 0 from public.live_where_shared('colis', 'faux')) and (select count(*) = 0 from public.live_where_shared('colis', null)) and (select count(*) = 0 from public.live_where_shared('autocar', th.tok(1))), 'autre destinataire ou faux lien : rien');
select th.expect_error('select * from public.live_where(''colis'', th.leg(1))', 'permission denied', 'visiteur sans lien refusé'); select th.expect_error('select public.live_here(''colis'', th.leg(1), 7, -5)', 'permission denied', 'visiteur n''envoie rien');
-- Tout près, une seule fois
select th.check_true(th.n('public.notifications where topic like ''proche-colis:%''') = 0, 'pas encore tout près'); reset role; select th.old('10 seconds'); set role authenticated; select th.as_user(th.u(2)); select public.live_here('colis', th.leg(1), 7.6915, -5.031, 900);
select th.check_true(th.n('public.notifications where topic like ''proche-colis:%''') = 0, 'position imprécise : on n''annonce rien'); reset role; select th.old('10 seconds'); set role authenticated; select public.live_here('colis', th.leg(1), 7.6915, -5.031, 10);
select th.check_true(th.n('public.notifications where topic like ''proche-colis:%'' and title = ''Le coursier arrive chez le destinataire''') = 1, 'expéditeur prévenu à moins de 500 m');
select public.live_stop(th.leg(1)); reset role; update public.notifications set read_at = now() where topic like 'proche-colis:%'; set role authenticated; select public.live_here('colis', th.leg(1), 7.6915, -5.031, 10); select th.check_true(th.n('public.notifications where topic like ''proche-colis:%''') = 1, 'pas deux fois, même après un arrêt');
-- Changer de client
select public.live_here('colis', th.leg(4), 7.68, -5.02, 10); select th.as_user(th.u(1)); select th.check_true((select count(*) = 0 from public.live_where('colis', th.leg(1))) and (select lat = 7.68 from public.live_where('colis', th.leg(4))), 'en partant vers un autre client, le précédent ne voit plus');
reset role; select th.old('16 minutes'); set role authenticated; select th.check_true((select count(*) = 0 from public.live_where('colis', th.leg(4))), 'position trop vieille : cachée');
select public.live_stop(th.leg(4)); select th.check_true(th.n('public.live_spots') = 1, 'un autre n''arrête pas'); select th.as_user(th.u(2)); select public.live_stop(th.leg(4)); select th.check_true(th.n('public.live_spots') = 0, 'le coursier arrête quand il veut');
select public.live_here('colis', th.leg(1), 7.7, -5.05); reset role; update public.colis_legs set attempts = 1 where id = th.leg(1); select th.check_true(th.n('public.live_spots') = 0, 'effacée après un passage manqué');
set role authenticated; select public.live_here('colis', th.leg(1), 7.7, -5.05); reset role; set session_replication_role = origin; update public.colis_legs set status = 'terminee' where id = th.leg(1); select th.check_true(th.n('public.live_spots') = 0, 'effacée à la livraison');
set role authenticated; select th.check_true(not public.live_here('colis', th.leg(1), 7.7, -5.05), 'livré : la page du coursier s''arrête');
-- Autocar
select th.as_user(th.u(4)); select th.check_true(not public.live_here('autocar', th.trip(1), 6.5, -5), 'autocar pas parti : rien');
reset role; set session_replication_role = replica; update public.bus_departures set status = 'en_route' where id = th.trip(1); set session_replication_role = origin;
set role authenticated; select th.as_user(th.u(2)); select th.check_true(not public.live_here('autocar', th.trip(1), 6.5, -5), 'un autre chauffeur n''envoie rien');
select th.as_user(th.u(4)); select th.check_true(public.live_here('autocar', th.trip(1), 6.5, -5, 20), 'le chauffeur montre l''autocar');
select th.as_user(th.u(5)); select th.check_true((select lat = 6.5 from public.live_where('autocar', th.trip(1))), 'le voyageur à bord voit'); select th.as_user(th.u(6)); select th.check_true((select count(*) = 0 from public.live_where('autocar', th.trip(1))), 'un billet sans être monté ne suffit pas'); select th.as_user(th.u(1)); select th.check_true((select count(*) = 0 from public.live_where('autocar', th.trip(1))), 'un étranger ne voit rien');
set role anon; select th.as_user(null); select th.check_true((select count(*) = 1 from public.live_where_shared('autocar', 'jeton-bus-0045-abcdefghijklmn')) and (select count(*) = 0 from public.live_where_shared('autocar', 'jeton-bus-0046-abcdefghijklmn')) and (select count(*) = 0 from public.live_where_shared('colis', 'jeton-bus-0045-abcdefghijklmn')), 'le proche d''un voyageur à bord voit, pas les autres');
reset role; select th.old('50 minutes'); set role anon; select th.check_true((select count(*) = 1 from public.live_where_shared('autocar', 'jeton-bus-0045-abcdefghijklmn')), 'route sans réseau : dernière position gardée 1 h'); reset role; select th.old('61 minutes'); set role anon; select th.check_true((select count(*) = 0 from public.live_where_shared('autocar', 'jeton-bus-0045-abcdefghijklmn')), 'puis cachée');
reset role; select th.old('1 minute'); update public.sec_shares set expires_at = now() - interval '1 minute' where object_id = th.trip(11); set role anon; select th.check_true((select count(*) = 0 from public.live_where_shared('autocar', 'jeton-bus-0045-abcdefghijklmn')), 'partage arrêté : rien');
reset role; alter table public.bus_departures disable trigger user; alter table public.bus_departures enable trigger live_forget; update public.bus_departures set status = 'termine' where id = th.trip(1); alter table public.bus_departures enable trigger user; select th.check_true(th.n('public.live_spots') = 0, 'effacée à l''arrivée');
select th.check_true('live_spots' = any(public.backup_skip()) and 'vtc_live' = any(public.backup_skip()), 'positions absentes de la sauvegarde');
select th.check_true((select count(*) = 23 from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 'visiteurs : une seule fonction de plus');
do $$ begin raise notice '=== LOT 45 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
