-- Tests réels du Lot 21 (recherche sans compte, mes voyages).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000205' || n::text $$;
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
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'vis' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225070666666' || n) from (values (1,'Vera Visiteuse'),(5,'Chauffeur Secret'),(6,'Patron Secret')) x(n, nm);
insert into public.profile_roles (profile_id, role, status) values (th.u(5)::uuid, 'chauffeur_vtc', 'actif'), (th.u(5)::uuid, 'conducteur_covoiturage', 'actif'), (th.u(5)::uuid, 'loueur', 'actif'), (th.u(6)::uuid, 'compagnie', 'actif'), (th.u(6)::uuid, 'operateur_tp', 'actif');
select public.wallet_post(th.u(1)::uuid, 300000, 'recharge_simulee', 'essai', null); update public.profiles set id_verified = true where id = th.u(1)::uuid;
insert into public.bus_companies (id, owner_id, name) values (th.u(6)::uuid, th.u(6)::uuid, 'Cie Vitrine'); insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.u(1)::uuid, th.u(6)::uuid, 'VIS1', 'Grand', 50, true);
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa, sales_open) select th.u(n)::uuid, th.u(6)::uuid, th.u(1)::uuid, 'Korhogo', 'San Pédro', now() + make_interval(days => d), now() + make_interval(days => d, hours => 9), 15000, o from (values (1, 2, true), (2, 4, true), (3, 5, false), (4, -1, true)) x(n, d, o);
insert into public.carpool_circles (id, owner_id, name, kind, code) select th.u(1)::uuid, th.u(5)::uuid, 'Groupe prive', (select kind from public.carpool_circles limit 1), 'VIS123' where exists (select 1 from public.carpool_circles);
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa, stops, women_only, circle_id) values (th.u(1)::uuid, th.u(5)::uuid, 'Korhogo', 'San Pédro', now() + interval '2 days', 3, 12000, '{Yamoussoukro}', false, null), (th.u(2)::uuid, th.u(5)::uuid, 'Korhogo', 'San Pédro', now() + interval '3 days', 3, 12000, '{}', true, null), (th.u(3)::uuid, th.u(5)::uuid, 'Korhogo', 'San Pédro', now() + interval '4 days', 3, 12000, '{}', false, th.u(1)::uuid);
insert into public.tp_operators (profile_id, name) values (th.u(6)::uuid, 'Reseau V22'); insert into public.tp_lines (id, operator_id, code, mode, first_time, last_time, frequency_min, fare_fcfa, status) values (th.u(1)::uuid, th.u(6)::uuid, 'V22', 'bus', '05:00', '22:00', 15, 300, 'publiee');
insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status) values (th.u(1)::uuid, th.u(5)::uuid, 'voiture', 'VIS LOC', 'Kia Vitrine', 'San Pédro', 'Bardot', 18000, 50000, 'publiee'), (th.u(2)::uuid, th.u(5)::uuid, 'voiture', 'VIS NON', 'Pas validee', 'San Pédro', 'Bardot', 5000, 0, 'en_validation');

-- ===== Visiteur sans compte =====
set role anon; select th.as_user(null);
select th.check_true((select count(*) filter (where service = 'autocar') = 2 and count(*) filter (where service = 'covoiturage') = 1 from public.vis_trips('Korhogo', 'San Pédro')), 'visiteur : 2 autocars en vente et 1 covoiturage ouvert à tous');
select th.check_true((select bool_and(id <> all (array[th.u(2), th.u(3)]::uuid[])) from public.vis_trips('Korhogo', 'San Pédro') where service = 'covoiturage'), 'trajets entre femmes et groupes privés : invisibles');
select th.check_true((select t::text not like '%Secret%' and t.company = 'Cie Vitrine' and t.price_fcfa = 15000 and t.seats_left = 50 from public.vis_trips('Korhogo', 'San Pédro') t where t.service = 'autocar' order by departs_at limit 1) and (select t.company is null and t::text not like '%Secret%' from public.vis_trips('Korhogo', 'San Pédro') t where t.service = 'covoiturage'), 'aucun nom de personne');
select th.check_true((select count(*) = 1 and min(price_fcfa) < 12000 from public.vis_trips('Korhogo', 'Yamoussoukro') where id = th.u(1)::uuid), 'covoiturage jusqu''à une étape, moins cher'); select th.check_true((select count(*) = 0 from public.vis_trips('San Pédro', 'Korhogo') where id in (th.u(1)::uuid, th.u(2)::uuid)), 'pas dans le mauvais sens');
select th.check_true((select count(*) = 1 from public.vis_trips('Korhogo', 'San Pédro', ((now() + interval '4 days') at time zone 'Africa/Abidjan')::date)), 'recherche par jour');
select th.check_true((select count(*) = 6 and min(price_fcfa) = 1900 from public.vis_vtc('Plateau', 'Cocody')), 'VTC : prix par catégorie'); select th.expect_error($q$select * from public.vis_vtc('Plateau', 'Lune')$q$, 'Zone', 'VTC : quartier inconnu');
select th.check_true((select bool_and(service = 'colis' and price_fcfa > 0) from public.vis_goods('Abidjan', 'Bouaké', 4)) and (select count(*) = 6 and bool_and(service = 'fret') from public.vis_goods('Abidjan', 'Bouaké', 5000)), 'colis ou fret selon le poids'); select th.expect_error($q$select * from public.vis_goods('Abidjan', 'Bouaké', 100)$q$, '30 et 500', 'entre les deux : expliqué'); select th.expect_error($q$select * from public.vis_goods('Abidjan', 'Paris', 4)$q$, 'Liaison', 'ville inconnue');
select th.check_true((select count(*) = 1 and min(model) = 'Kia Vitrine' from public.vis_rentals('San Pédro', current_date + 1, current_date + 2)), 'location : annonces validées seulement'); select th.expect_error($q$select * from public.vis_rentals('San Pédro', current_date - 3, current_date)$q$, 'Dates', 'location : dates passées');
select th.expect_error('select * from public.' || t, 'permission denied', 'visiteur : ' || t) from unnest(array['vis_my()']) t;
select th.check_true((select count(*) from public.bus_companies) + (select count(*) from public.profiles) = 0, 'visiteur : les fiches restent illisibles directement');

-- ===== Mêmes prix une fois connecté, puis « Mes voyages » =====
set role authenticated; select th.as_user(th.u(1));
select th.check_true((select array_agg(price_fcfa order by category) from public.vtc_quote_trip('Plateau', 'Cocody')) = (select array_agg(price_fcfa order by category::vtc_category) from public.vis_vtc('Plateau', 'Cocody')) and (select price_fcfa from public.fret_quote('Abidjan', 'Bouaké', 5000, 'semi')) = (select price_fcfa from public.vis_goods('Abidjan', 'Bouaké', 5000) where label = 'semi'), 'prix annoncé = prix réel');
select th.check_true((select count(*) = 0 from public.vis_my()), 'rien au départ');
select public.bus_book(th.u(2)::uuid, '[{"seat":2,"name":"Vera"}]', 0); select public.carpool_book(th.u(1)::uuid, 1, 'Korhogo', 'San Pédro'); select public.vtc_book('Plateau', 'Cocody', 'eco'); select public.tp_buy('ticket', th.u(1)::uuid, null, 300);
select public.colis_send(th.u(1)::uuid, 'Koffi Destin', '0708091011', 4, 'petit', 'standard', (enum_range(null::colis_tier))[1], 20000, true); select public.fret_create('Abidjan', 'Bouaké', 'Zone 4 rue des usines', 'Marché de gros', current_date + 3, (enum_range(null::fret_cargo_type))[1], 'plateau', 'Riz', 1000, 5, 'Koffi Destin', '0708091011', null, true);
select public.rental_request(th.u(1)::uuid, current_date + 6, current_date + 6, false, 'PC-12345', true, 68000);
select th.check_true((select count(distinct service) = 7 and bool_and(state = 'en_cours' and at is not null) from public.vis_my()), 'les 7 services sur une page'); select th.check_true((select array_agg(at) = array_agg(at order by at) from (select at from public.vis_my()) x), 'le plus proche en premier'); select th.check_true((select paid_fcfa = 0 from public.vis_my() where service = 'fret'), 'fret en attente d''offres : rien payé');
select public.vtc_cancel_ride((select id from public.vis_my() where service = 'vtc')); select th.check_true((select state = 'annule' and refunded_fcfa = 1900 from public.vis_my() where service = 'vtc') and (select service <> 'vtc' from public.vis_my() limit 1), 'course annulée : passe après'); select th.as_user(th.u(5)); select th.check_true((select count(*) = 0 from public.vis_my()), 'chacun ne voit que les siens');
reset role; select th.check_true((select string_agg(distinct p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'execute') and p.prorettype <> 'trigger'::regtype) = 'colis_track,fret_track,growth_visit,sec_shared,sup_create,tp_passages,tp_plan,tp_visible,vis_goods,vis_rentals,vis_trips,vis_vtc', 'liste exacte des fonctions ouvertes aux visiteurs');
\echo '=== LOT 21 : TOUS LES CONTRÔLES PASSENT ==='
