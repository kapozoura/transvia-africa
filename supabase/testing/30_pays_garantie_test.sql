-- Tests réels du Lot 31 (pays, autocar international, correspondance garantie).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000240' || n::text $$;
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
-- 1 fondateur, 2 admin, 3 voyageuse, 4 patron compagnie, 5 chauffeur VTC, 6 voyageur, 7 agent d'une entreprise, 8 patronne d'entreprise
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'pay' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225074444555' || n) from (values (1,'Fonda Pays'),(2,'Admin Pays'),(3,'Vera Pays'),(4,'Patron Pays'),(5,'Chauffeur Pays'),(6,'Vic Pays'),(7,'Cedric Pays'),(8,'Paule Pays')) x(n, nm);
update public.profiles set staff_role = (array['fondateur', 'admin'])[right(id::text, 1)::int]::staff_role where id in (th.u(1)::uuid, th.u(2)::uuid);
insert into public.profile_roles (profile_id, role, status) values (th.u(4)::uuid, 'compagnie', 'actif'), (th.u(5)::uuid, 'chauffeur_vtc', 'actif');
select public.wallet_post(th.u(n)::uuid, 500000, 'recharge_simulee', 'essai', null) from unnest(array[3, 6, 8]) n;
insert into public.bus_companies (id, owner_id, name) values (th.u(4)::uuid, th.u(4)::uuid, 'Cie Pays');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) select th.u(n)::uuid, th.u(4)::uuid, 'PAY' || n, 'Grand', 50, true from generate_series(1, 6) n;
create temp table g0 (g bigint); grant all on g0 to authenticated;
create function th.bk(p_k text) returns public.bus_bookings language sql security definer as $$ select b from public.bus_bookings b where id = th.id(p_k) $$;
grant execute on all functions in schema th to anon, authenticated;
set role authenticated; select th.as_user(th.u(1)); insert into g0 select gap_fcfa from public.fin_overview();

-- ===== Pays fermés au départ =====
select th.as_user(null); set role anon; select th.check_true((select count(*) = 1 and min(country) = 'Côte d''Ivoire' and (array_agg(cities))[1:1] = array[array['Abidjan', 'Bouaké', 'Korhogo', 'San Pédro', 'Yamoussoukro']] from public.vis_places()), 'au départ, seule la Côte d''Ivoire est ouverte'); set role authenticated;
select th.as_user(th.u(4)); select th.expect_error($q$select public.bus_publish_departure(th.u(1)::uuid, 'Abidjan', 'Ouagadougou', now() + interval '2 days', now() + interval '3 days', 25000)$q$, 'pas ouvert dans ce pays pour le moment : Burkina Faso', 'pays fermé : pas de départ'); select th.expect_error($q$select public.bus_publish_departure(th.u(1)::uuid, 'Abidjan', 'Paris', now() + interval '2 days', now() + interval '3 days', 25000)$q$, 'Liaison non disponible', 'ville inconnue'); select th.expect_error($q$select public.queue_open('Bamako', true)$q$, 'Choisissez la ville', 'pas de file dans un pays fermé');
select th.expect_error($q$select public.vis_goods('Dakar', 'Thiès', 5)$q$, 'Liaison non disponible', 'pas de prix colis dans un pays fermé');
select th.as_user(th.u(2)); select th.expect_error($q$select public.country_set('BF', true)$q$, 'Réservé', 'l''Admin n''ouvre pas un pays'); select th.expect_error('select * from public.country_list()', 'Réservé', 'ni ne voit la page');
select th.as_user(th.u(1)); select th.expect_error($q$select public.country_set('CI', false)$q$, 'toujours ouverte', 'la Côte d''Ivoire ne se ferme pas'); select th.expect_error($q$select public.country_distance('Abidjan', 'Bouaké', 400)$q$, 'pays est fermé', 'distance d''un pays ouvert : figée');
select public.country_distance('Sikasso', 'Bamako', 380); select th.check_true((select routes @> '[{"a": "Bamako", "b": "Sikasso", "km": 380}]' and not open from public.country_list() where code = 'ML'), 'distance corrigée avant l''ouverture');
select th.expect_error($q$select public.country_numbers('ML', '{"pompiers": "18"}')$q$, 'au moins un numéro', 'numéros de secours obligatoires'); select th.expect_error($q$select public.country_numbers('ML', '{"police": "abc"}')$q$, 'invalide', 'numéro invalide'); select public.country_numbers('ML', '{"police": "17", "pompiers": "18", "medical": " ", "urgences": "112"}'); select th.check_true((select numbers = '{"police": "17", "pompiers": "18", "urgences": "112"}' from public.country_list() where code = 'ML'), 'numéros enregistrés');
select th.check_true(public.country_set('BF', true) = 'Burkina Faso', 'Burkina Faso ouvert'); select th.expect_error($q$select public.country_set('BF', true)$q$, 'Rien à changer', 'déjà ouvert');

-- ===== Autocar international =====
select th.as_user(th.u(4)); select th.keep('D1', public.bus_publish_departure(th.u(1)::uuid, 'Abidjan', 'Ouagadougou', now() + interval '2 days', now() + interval '3 days', 25000)); select th.keep('D2', public.bus_publish_departure(th.u(2)::uuid, 'Ouagadougou', 'Bobo-Dioulasso', now() + interval '2 days', now() + interval '2 days 6 hours', 8000));
reset role; select th.check_true((select intl from public.bus_departures where id = th.id('D1')) and not (select intl from public.bus_departures where id = th.id('D2')), 'départ international reconnu'); set role authenticated;
select th.as_user(th.u(3)); select th.check_true((select count(*) = 1 from public.bus_search('Abidjan', 'Ouagadougou', null)) and (select count(*) = 1 from public.vis_trips('Abidjan', 'Ouagadougou', null)), 'visible dans la recherche'); select th.keep('I', public.bus_book(th.id('D1'), '[{"seat": 2, "name": "Vera Pays"}]', 0)); select th.check_true((th.bk('I')).total_fcfa = 25000, 'billet international payé en FCFA');
select th.check_true((select count(*) = 0 from public.colis_departures('Abidjan', 'Ouagadougou')) and (select count(*) = 1 from public.colis_departures('Ouagadougou', 'Bobo-Dioulasso')), 'colis : dans le pays, pas à travers la frontière'); select th.expect_error($q$select public.colis_quote(th.id('D1'), 2, 'petit', 'standard', 'standard')$q$, 'ne passent pas encore les frontières', 'pas de colis international'); select th.check_true((select count(*) > 0 from public.vis_goods('Ouagadougou', 'Bobo-Dioulasso', 5)), 'prix colis au Burkina Faso'); select th.expect_error($q$select * from public.fret_quote('Abidjan', 'Ouagadougou', 1000, 'plateau')$q$, 'Liaison non disponible', 'pas de fret international');
select th.as_user(th.u(1)); select public.country_set('BF', false); select th.as_user(th.u(6)); select th.expect_error($q$select public.bus_book(th.id('D1'), '[{"seat": 3, "name": "Vic Pays"}]', 0)$q$, 'pas ouvert dans ce pays', 'pays refermé : plus de vente'); select th.check_true((select count(*) = 0 from public.bus_search(null, 'Ouagadougou', null)), 'ni dans la recherche');
select th.as_user(th.u(3)); select public.bus_cancel_booking(th.id('I')); select th.check_true(th.bal(3) = 500000, 'un billet déjà pris reste remboursable');

-- ===== Correspondance garantie =====
reset role;
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) select th.u(n)::uuid, th.u(4)::uuid, th.u(n)::uuid, 'Abidjan', 'Bouaké', now() + make_interval(mins => 60 + n), now() + interval '7 hours', 6000 from generate_series(3, 6) n;
insert into public.vtc_vehicles (id, owner_id, plate, model, category, approved) values (th.u(5)::uuid, th.u(5)::uuid, 'PAYVTC', 'Yaris', 'standard', true);
create function th.ride(p_k text, p_who int, p_status text, p_arr int, p_start int, p_end int, p_launched boolean default true) returns void language plpgsql security definer as $$      -- minutes par rapport à l'heure prévue du VTC
declare v uuid; s timestamptz := now() - interval '40 minutes';
begin
  insert into public.vtc_rides (ref, passenger_id, driver_id, vehicle_id, category, pickup, dropoff, distance_km, price_fcfa, pin, status, scheduled_at, launched) values ('TVV-' || p_k, th.u(p_who)::uuid, th.u(5)::uuid, th.u(5)::uuid, 'standard', 'Cocody', 'Adjamé', 8, 3000, '1234', 'demande', s, p_launched) returning id into v;
  alter table public.vtc_rides disable trigger user;
  update public.vtc_rides set status = p_status::vtc_ride_status, arrived_at = s + make_interval(mins => p_arr), started_at = s + make_interval(mins => p_start), ended_at = s + make_interval(mins => p_end) where id = v;
  alter table public.vtc_rides enable trigger user;
  insert into public.bus_rides (ride_id, booking_id, kind, gap) values (v, th.id(p_k), 'aller', interval '-60 minutes');
end $$;
grant execute on all functions in schema th to anon, authenticated;
set role authenticated;
select th.as_user(th.u(3)); select th.keep('G1', public.bus_book(th.u(3)::uuid, '[{"seat": 2, "name": "Vera"}]', 0)); select th.keep('G2', public.bus_book(th.u(4)::uuid, '[{"seat": 2, "name": "Vera"}]', 0)); select th.keep('G5', public.bus_book(th.u(6)::uuid, '[{"seat": 2, "name": "Vera"}]', 0));
select th.as_user(th.u(6)); select th.keep('G3', public.bus_book(th.u(5)::uuid, '[{"seat": 2, "name": "Vic"}]', 0)); select th.keep('G4', public.bus_book(th.u(3)::uuid, '[{"seat": 3, "name": "Vic"}]', 0));
-- Entreprise : le billet d'un collaborateur
select th.as_user(th.u(8)); select public.fret_company_save('Usine Pays', null); select th.keep('c', (select id from public.corp_accounts())); select public.fret_company_invite('pay7@test.ci', 100000); select th.as_user(th.u(7)); select public.fret_company_answer(th.id('c'), true); select public.corp_order(th.id('c'), 'autocar', jsonb_build_object('p_departure', th.u(3), 'p_seats', '[{"seat": 6, "name": "Cedric"}]'::jsonb, 'p_baggage_extra', 0), ''); select th.keep('G6', (select id from public.bus_my_bookings() limit 1));
reset role;
select th.ride('G1', 3, 'terminee', 20, 22, 60);        -- chauffeur arrivé 20 min en retard, déposé après le départ
select th.ride('G2', 3, 'terminee', 0, 25, 60);         -- voyageuse descendue 25 min après
select th.ride('G5', 3, 'terminee', 0, 2, 20);          -- déposée à temps, autocar raté quand même
select th.ride('G3', 6, 'annulee_chauffeur', null, null, 15);
select th.ride('G6', 7, 'en_cours', 1, 3, null);        -- à l'heure, bloqué dans les embouteillages
set role authenticated; select th.as_user(th.u(1)); select th.check_true((select gap_fcfa from public.fin_overview()) = (select g from g0) - 5 * 3000, 'cinq courses fabriquées sans paiement : écart connu'); select th.as_user(th.u(4)); select public.bus_start_departure(th.u(n)::uuid) from generate_series(3, 6) n;
reset role; select th.as_user(null); select public.sys_tick(); select th.check_true((select bool_and(guarantee_fcfa is null) from public.bus_bookings where departure_id = th.u(3)::uuid), 'rien avant 5 minutes');
update public.bus_departures set left_at = now() - interval '6 minutes' where company_id = th.u(4)::uuid and left_at is not null; select public.sys_tick(); select public.sys_tick();
select th.check_true((th.bk('G1')).guarantee_fcfa = 6000 and (th.bk('G1')).refunded_fcfa = 6000 and (th.bk('G1')).status = 'no_show' and (th.bk('G1')).company_net_fcfa = 5520, 'chauffeur en retard : billet rendu, compagnie payée'); select th.expect(3, 'garantie:' || th.id('G1'), 'Correspondance garantie : 6 000 FCFA rendus | Votre VTC%', 'voyageuse prévenue');
select th.check_true((th.bk('G2')).guarantee_fcfa = 0 and (th.bk('G2')).status = 'confirme', 'voyageuse en retard : pas couverte'); select th.check_true((th.bk('G5')).guarantee_fcfa = 0, 'déposée à temps : pas couverte'); select th.check_true((th.bk('G3')).guarantee_fcfa = 6000, 'chauffeur qui se désiste : couvert'); select th.check_true((th.bk('G4')).guarantee_fcfa is null, 'sans VTC réservé : rien');
select th.check_true((th.bk('G6')).guarantee_fcfa = 6000 and th.bal(7) = 0 and th.bal(8) = 500000, 'payé par une entreprise : l''argent lui revient'); select th.check_true(th.bal(3) = 500000 - 12000 and th.bal(6) = 500000 - 6000, 'une seule fois chacun');
set role authenticated; select th.as_user(th.u(4)); select public.bus_complete_departure(th.u(3)::uuid); select th.check_true((th.bk('G1')).refunded_fcfa = 6000 and (th.bk('G1')).company_net_fcfa = 5520 and (th.bk('G4')).status = 'no_show', 'arrivée : pas payé deux fois'); select th.check_true((select refunded_fcfa = 0 or refunded_fcfa = 25000 from public.bus_company_stats(30)), 'la garantie n''est pas comptée comme un remboursement de la compagnie');
select th.as_user(th.u(1)); select th.check_true((select gap_fcfa = (select g from g0) - 5 * 3000 from public.fin_overview()), 'comptabilité juste : la garantie est à la charge de Transvia');

-- ===== Droits =====
select th.expect_error('select * from public.countries', 'permission denied', 'table des pays fermée'); select th.expect_error('select public.bus_guarantee_run()', 'permission denied', 'garantie : tâche automatique seulement'); select th.expect_error($q$select public.city_open('Abidjan')$q$, 'permission denied', 'fonctions internes fermées');
reset role; select th.check_true((select string_agg(distinct p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'execute') and p.prorettype <> 'trigger'::regtype) = 'colis_track,fret_track,growth_visit,queue_board,sec_shared,sup_create,svc_closed,tp_passages,tp_plan,tp_visible,vis_goods,vis_places,vis_rentals,vis_trips,vis_vtc', 'fonctions ouvertes aux visiteurs : la liste prévue, plus les pays ouverts');
drop schema th cascade;
select '=== LOT 31 : TOUS LES CONTRÔLES PASSENT ===' as resultat;
