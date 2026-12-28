-- Tests réels du Lot 41 (lieu donné par le destinataire).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000410' || n::text $$;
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
create function th.leg(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004300' || lpad(n::text, 2, '0'))::uuid $$;
create function th.trip(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004200' || lpad(n::text, 2, '0'))::uuid $$;
create function th.tok(n int) returns text language sql security definer as $$ select place_token from public.colis_legs where id = th.leg(n) $$;
grant execute on all functions in schema th to anon, authenticated;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'dest' || n || '@test.ci', jsonb_build_object('full_name', 'Awa Secret' || n, 'phone', '+225072277000' || n) from generate_series(1, 3) n;
delete from public.place_points; delete from public.notifications where topic like 'lieu%';
-- 1 expéditeur, 2 coursier, 3 étranger. Colis 1 et 2 : même envoi ; 4 : collecte ; 5 : point relais.
set session_replication_role = replica;
insert into public.colis_parcels (id, ref, sender_id, departure_id, recipient_name, recipient_phone, weight_kg, size, service, tier, declared_value_fcfa, transport_fcfa, insurance_fcfa, total_fcfa, otp, group_id)
  select th.leg(50 + n), 'TVC-DEST' || n, th.u(1)::uuid, gen_random_uuid(), 'Dest', '+2250700000000', 2, 'petit', 'standard', 'standard', 1000, 1000, 0, 1000, '123456', case when n < 3 then th.leg(90) end from generate_series(1, 5) n;
insert into public.colis_legs (id, parcel_id, kind, city, zone, address, contact_name, contact_phone, fee_fcfa, status, courier_id, relay_id)
  select th.leg(n), th.leg(50 + n), case when n = 4 then 'collecte' else 'livraison' end, 'Bouaké', 'Centre', 'Rue 12', 'Koffi Privé', '+2250700000000', 1000, case when n = 1 then 'prise' else 'disponible' end, case when n = 1 then th.u(2)::uuid end, case when n = 5 then gen_random_uuid() end from generate_series(1, 5) n;
set session_replication_role = origin;
select th.check_true((select count(distinct place_token) = count(*) and bool_and(length(place_token) = 32) from public.colis_legs), 'un lien différent par colis');
set role anon; select th.as_user(null);
select th.check_true((select sender = 'Awa' and recipient = 'Koffi' and address = 'Rue 12' and lat is null from public.point_link_get(th.tok(1))), 'la page montre l''essentiel, sans nom de famille');
select th.check_true((select count(*) = 0 from public.point_link_get('faux')) and (select count(*) = 0 from public.point_link_get(null)) and (select count(*) = 0 from public.point_link_get(th.tok(4))) and (select count(*) = 0 from public.point_link_get(th.tok(5))), 'faux lien, collecte, point relais : rien');
select th.expect_error('select public.point_link_set(''faux'', 7.69, -5.03)', 'plus valable', 'faux lien'); select th.expect_error('select public.point_link_set(null, 7.69, -5.03)', 'plus valable', 'lien vide'); select th.expect_error('select public.point_link_set(th.tok(4), 7.69, -5.03)', 'plus valable', 'collecte refusée');
select th.expect_error('select public.point_link_set(th.tok(1), 5.34, -4.02)', 'ville : Bouaké', 'autre ville'); select th.expect_error('select public.point_link_set(th.tok(1))', 'Placez le repère', 'rien d''indiqué');
select th.expect_error('select * from public.point_links(array[th.leg(51)])', 'permission denied', 'liens : pas pour un visiteur'); select th.expect_error('select * from public.colis_legs', 'permission denied', 'table fermée');
select public.point_link_set(th.tok(1), 7.695, -5.035, '  2e   étage ');
select th.check_true((select lat = 7.695 and note = '2e étage' from public.point_link_get(th.tok(2))), 'même envoi : les deux colis');
select th.check_true(th.n('public.notifications where topic like ''lieu:%''') = 1 and th.n('public.notifications where topic like ''lieu-client:%''') = 1, 'coursier et expéditeur prévenus une fois');
select public.point_link_set(th.tok(1), 7.695, -5.035, '2e étage'); select th.check_true(th.n('public.colis_legs where place_changes = 1') = 1, 'sans changement : rien ne compte');
set role authenticated; select th.as_user(th.u(2)); select th.check_true((select note = '2e étage' and by_recipient from public.points_get(array[th.leg(1)])), 'le coursier voit le repère et l''indication');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 0 from public.points_get(array[th.leg(1)])) and (select count(*) = 0 from public.point_links(array[th.leg(51)])), 'étranger : ni lieu ni lien');
select th.as_user(th.u(1)); select th.check_true((select count(*) = 3 from public.point_links(array[th.leg(51), th.leg(52), th.leg(53), th.leg(54), th.leg(55)])), 'expéditeur : liens des livraisons à domicile');
select public.point_set_leg(th.leg(1), 7.7, -5.04); select th.check_true((select lat = 7.7 and note = '2e étage' from public.points_get(array[th.leg(1)])), 'l''expéditeur déplace le repère, l''indication reste');
set role anon; select th.as_user(null); select public.point_link_set(th.tok(3), null, null, 'Portail vert'); select th.check_true((select lat is null and note = 'Portail vert' from public.point_link_get(th.tok(3))), 'indication seule acceptée');
reset role; update public.colis_legs set place_changes = 20 where id = th.leg(3); set role anon; select th.expect_error('select public.point_link_set(th.tok(3), 7.69, -5.03)', 'Trop de changements', 'vingt changements au plus');
reset role; update public.colis_legs set status = 'terminee' where id = th.leg(1); set role anon; select th.check_true((select count(*) = 0 from public.point_link_get(th.tok(1))), 'livré : le lien ne montre plus rien'); select th.expect_error('select public.point_link_set(th.tok(1), 7.69, -5.03)', 'plus valable', 'livré : le lien est mort');
reset role; select th.check_true((select count(*) = 22 from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 'visiteurs : deux fonctions de plus');
do $$ begin raise notice '=== LOT 41 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
