-- Tests réels du Lot 58 (compagnie d'essai).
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
create or replace function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000580' || n::text $$;
-- 1 Fondateur, 2 compagnie qui essaie, 3 autre vraie personne, 4 à 9 comptes fictifs.
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'essaibus' || n || case when n < 4 then '@test.ci' else '@essai.transvia.invalid' end, jsonb_build_object('full_name', 'Bus ' || n, 'phone', '+225072258000' || n) from generate_series(1, 9) n;
select th.go('update public.profiles set staff_role = null'); select th.go('update public.profiles set staff_role = ''fondateur'' where id = th.u(1)::uuid'); select th.go('update public.pay_config set mode = ''essai'', sim = true, sim_error = null'); delete from public.service_closures;
select th.go('insert into public.wallets (profile_id, balance_fcfa) select th.u(n)::uuid, 900000 from generate_series(1, 9) n on conflict (profile_id) do update set balance_fcfa = 900000');
create function th.dep() returns uuid language sql security definer as $$ select d.id from public.bus_departures d join public.bus_companies c on c.id = d.company_id where c.owner_id = th.u(2)::uuid order by d.created_at desc, d.departs_at limit 1 $$; grant execute on function th.dep() to authenticated;
set role authenticated; select th.as_user(th.u(2)); select public.space_open('compagnie'); select th.check_true(public.space_mine()->'open' ? 'compagnie' and auth.uid() = th.u(2)::uuid, 'espace ouvert, et la personne reste elle-même');
select th.check_true((select count(*) = 4 and sum(sold) >= 8 from public.bus_company_departures()), 'quatre départs, déjà des voyageurs'); select th.expect_error('select public.space_open(''compagnie'')', 'déjà ce métier', 'une seule fois'); select th.expect_error('select public.space_open_solo(''loueur'')', 'permission denied', 'fonction interne fermée'); select th.expect_error('select * from public.sim_travellers(array[]::uuid[])', 'permission denied', 'voyageurs fictifs : internes');
-- Invisible et fermée aux vraies personnes
select th.as_user(th.u(3)); select th.check_true(not exists (select 1 from public.bus_search(null, null, null) where company_name like 'Ma compagnie%') and not exists (select 1 from public.vis_trips('Abidjan', 'Yamoussoukro') where company like 'Ma compagnie%') and not exists (select 1 from public.colis_departures(null, null) where company_name like 'Ma compagnie%'), 'invisible dans les recherches');
select th.expect_error($$select public.bus_book(th.dep(), '[{"seat":40,"name":"Awa"}]', 0)$$, 'clients fictifs', 'pas de billet pour une vraie personne'); select th.expect_error($$select public.colis_send(th.dep(), 'Koffi', '0708091011', 2, 'petit', 'standard', 'standard', 5000, true, null, null)$$, 'clients fictifs', 'pas de colis non plus');
-- La compagnie travaille
select th.as_user(th.u(2)); select public.colis_receive(th.dep(), ref, weight_kg) from public.colis_manifest(th.dep()); select th.check_true(public.bus_desk_sell(th.dep(), '[{"seat":49,"name":"Client guichet"}]', 0) is not null, 'vente au guichet'); select public.bus_board(th.dep(), booking_ref) from (select distinct booking_ref from public.bus_manifest(th.dep())) m;
select public.bus_start_departure(th.dep()); select th.expect_error('select public.space_close(''compagnie'')', 'en route', 'autocar en route : pas de fermeture'); create temp table dd as select th.dep() id; select th.check_true(public.bus_complete_departure((select id from dd)) > 0, 'arrivée : la compagnie est payée');
reset role; create temp table av as select t.* from public.sim_travellers(public.sim_ids()) t where act like '%bus_rate%'; select th.check_true((select count(*) from av) between 1 and 10, 'les voyageurs vont donner leur avis'); do $$ declare t record; begin for t in select * from av loop perform public.sim_as(t.who); execute t.act; end loop; perform public.sim_codes(public.sim_ids()); end $$;
select th.check_true((select count(*) from public.bus_ratings r join public.bus_companies c on c.id = r.company_id where c.owner_id = th.u(2)::uuid) >= 1 and exists (select 1 from public.notifications where profile_id = th.u(2)::uuid and topic like 'code-essai:%'), 'avis reçus, codes des colis donnés');
set role authenticated; select th.as_user(th.u(2)); select public.space_close('compagnie'); select th.check_true(not public.space_mine()->'open' ? 'compagnie' and public.bus_my_company() is not null, 'fermée'); select public.space_open('compagnie'); select th.check_true((select count(*) from public.bus_company_departures() where status = 'programme') = 4, 'rouverte');
reset role; select th.check_true(not exists (select 1 from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id where d.status = 'annule' and b.status = 'confirme'), 'départs annulés : voyageurs remboursés');
-- Fin
update auth.users set email = replace(email, 'essai.transvia.invalid', 'essai.transvia.com') where email like '%@essai.transvia.invalid'; select public.space_end(); select th.check_true(not exists (select 1 from public.test_spaces) and not exists (select 1 from public.profile_roles where profile_id = th.u(2)::uuid) and not exists (select 1 from public.bus_vehicles v join public.bus_companies c on c.id = v.company_id where c.owner_id = th.u(2)::uuid and v.approved), 'plus aucune compagnie d''essai en service');
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 27, 'visiteur : 27 fonctions, comme avant');
do $$ begin raise notice '=== LOT 58 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
