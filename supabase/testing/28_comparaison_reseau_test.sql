-- Tests réels du Lot 29 (comparaison d'une compagnie au réseau).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000220' || n::text $$;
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
begin
  if p_cond is not true then raise exception 'ECHEC %', p_label; end if;
  raise notice 'OK   %', p_label;
end $$;
create table th.ids (k text primary key, v uuid);
grant all on th.ids to anon, authenticated;
create function th.keep(p_k text, p_v uuid) returns void language sql security definer as $$ insert into th.ids values (p_k, p_v) $$;
create function th.id(p_k text) returns uuid language sql security definer as $$ select v from th.ids where k = p_k $$;
create function th.bal(n int) returns bigint language sql security definer as $$ select balance_fcfa from public.wallets where profile_id = th.u(n)::uuid $$;
grant execute on all functions in schema th to anon, authenticated;

-- dernière notification d'une personne sur un dossier
create function th.last(n int, p_topic text) returns text language sql security definer as $$
  select title || ' | ' || body || ' | ' || link from public.notifications where profile_id = th.u(n)::uuid and topic like p_topic || '%' order by id desc limit 1 $$;
create function th.expect(n int, p_topic text, p_like text, p_label text) returns void language plpgsql as $$
begin
  if th.last(n, p_topic) ilike p_like then raise notice 'OK   %', p_label; else raise exception 'ECHEC % : reçu "%"', p_label, coalesce(th.last(n, p_topic), 'rien'); end if;
end $$;
grant execute on all functions in schema th to anon, authenticated;
-- 1 à 5 : patrons de compagnie, 6 gestionnaire de la première, 7 agent de gare, 8 voyageur. On isole la période des tests précédents.
update public.bus_departures set departs_at = departs_at - interval '400 days', arrives_at = arrives_at - interval '400 days' where status in ('termine', 'annule');
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'net' || n || '@test.ci', jsonb_build_object('full_name', 'Patron ' || n, 'phone', '+225072222333' || n) from generate_series(1, 8) n;
insert into public.profile_roles (profile_id, role, status) select th.u(n)::uuid, 'compagnie', 'actif' from generate_series(1, 5) n;
insert into public.bus_companies (id, owner_id, name) select th.u(n)::uuid, th.u(n)::uuid, 'Reseau ' || n from generate_series(1, 5) n;
insert into public.bus_staff (company_id, profile_id, role) values (th.u(1)::uuid, th.u(6)::uuid, 'gestionnaire'), (th.u(1)::uuid, th.u(7)::uuid, 'gare');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) select th.u(n)::uuid, th.u(n)::uuid, 'NET' || n, 'Grand', 10, true from generate_series(1, 5) n;
create function th.trip(n int, p_status text, p_delay int, p_days int) returns void language sql security definer as $$ insert into public.bus_departures (company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa, status, delay_min) values (th.u(n)::uuid, th.u(n)::uuid, 'Abidjan', 'Bouaké', now() - make_interval(days => p_days), now() - make_interval(days => p_days) + interval '5 hours', 6000, p_status::bus_departure_status, p_delay) $$;
grant execute on all functions in schema th to authenticated;
select th.trip(1, 'termine', 0, 2), th.trip(1, 'termine', 40, 3), th.trip(1, 'annule', 0, 4), th.trip(1, 'annule', 0, 5), th.trip(2, 'termine', 0, 2), th.trip(3, 'termine', 0, 2);
set role authenticated; select th.as_user(th.u(1)); select th.check_true((select others = 2 and trips = 2 and on_time = 50 and cancelled = 50 and fill = 0 and net_on_time is null and net_fill is null and net_cancelled is null from public.bus_network_compare()), 'deux autres compagnies : mes chiffres seulement');
reset role; select th.trip(4, 'termine', 60, 2), th.trip(4, 'annule', 0, 3), th.trip(5, 'annule', 0, 2), th.trip(3, 'termine', 90, 50); set role authenticated;
select th.check_true((select others = 3 and net_on_time = 67 and net_cancelled = 17 and net_stars is null from public.bus_network_compare()), 'trois autres : moyenne, sans la compagnie qui n''a pas roulé ni les vieux départs');
select th.check_true((select net_on_time = 50 from public.bus_network_compare(90)), 'période plus longue'); select th.as_user(th.u(6)); select th.check_true((select trips = 2 from public.bus_network_compare()), 'le gestionnaire aussi');
select th.as_user(th.u(7)); select th.check_true((select count(*) = 0 from public.bus_network_compare()), 'pas l''agent de gare'); select th.as_user(th.u(8)); select th.check_true((select count(*) = 0 from public.bus_network_compare()), 'ni un voyageur');
select th.as_user(null); set role anon; select th.expect_error('select * from public.bus_network_compare()', 'permission denied', 'ni un visiteur');
reset role; update public.bus_departures set departs_at = departs_at + interval '400 days', arrives_at = arrives_at + interval '400 days' where departs_at < now() - interval '300 days' and status in ('termine', 'annule');
drop schema th cascade;
select '=== LOT 29 : TOUS LES CONTRÔLES PASSENT ===' as resultat;
