-- Tests réels du Lot 34 (confiance, voyages avec un changement, chiffres par pays).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000340' || n::text $$;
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
create function th.f(n int, s text) returns text language sql security definer as $$ select done || '/' || dropped || '/' || incidents || '/' || coalesce(score::text, '-') || '/' || array_to_string(badges, ',') from public.trust_facts(th.u(n)::uuid, s) $$;
grant execute on all functions in schema th to anon, authenticated;
-- 1 chauffeur et conducteur, 2 passager, 3 patron de compagnie, 4 fondateur, 5 autre conducteur
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'conf' || n || '@test.ci', jsonb_build_object('full_name', 'Conf ' || n, 'phone', '+225072233444' || n, 'city', 'Bouaké') from generate_series(1, 5) n;
update public.profiles set staff_role = 'fondateur' where id = th.u(4)::uuid;
insert into public.profile_roles (profile_id, role, status) values (th.u(1)::uuid, 'conducteur_covoiturage', 'actif'), (th.u(5)::uuid, 'conducteur_covoiturage', 'actif'), (th.u(3)::uuid, 'compagnie', 'actif');

select th.check_true(th.f(1, 'vtc') = '0/0/0/-/nouveau', 'sans course : nouveau, pas d''indice');
create function th.rides(p_n int, p_stars int, p_status text) returns void language sql security definer as $$
  insert into public.vtc_rides (ref, passenger_id, driver_id, category, pickup, dropoff, distance_km, price_fcfa, pin, status, rating)
  select 'T34' || gen_random_uuid(), th.u(2)::uuid, th.u(1)::uuid, 'standard', 'Cocody', 'Plateau', 5, 2000, '1234', p_status::vtc_ride_status, p_stars from generate_series(1, p_n) $$;
select th.rides(4, 5, 'terminee');
select th.check_true(th.f(1, 'vtc') = '4/0/0/82/', 'quatre courses notées 5, identité non vérifiée : 50 + 30 + 2');
update public.profiles set id_verified = true where id = th.u(1)::uuid;
select th.rides(1, 5, 'terminee');
select th.check_true(th.f(1, 'vtc') = '5/0/0/93/fiable,bien_note', 'identité vérifiée : fiable et bien noté');
select th.rides(1, null, 'annulee_chauffeur');
select th.check_true(th.f(1, 'vtc') = '5/1/0/88/bien_note', 'un désistement : plus « fiable », indice plus bas');
insert into public.sec_incidents (ref, service, object_id, trip_label, reporter_id, target_id, by_passenger, kind, description, status, decided_at) select 'SIG-T34', 'vtc', id, 'x', th.u(2)::uuid, th.u(1)::uuid, true, 'retard', 'texte de test', 'confirme', now() from public.vtc_rides where driver_id = th.u(1)::uuid limit 1;
select th.check_true(th.f(1, 'vtc') = '5/1/1/73/', 'signalement confirmé : 15 points de moins, plus « bien noté »');
update public.sec_incidents set decided_at = now() - interval '7 months' where ref = 'SIG-T34';
select th.check_true(th.f(1, 'vtc') = '5/1/0/88/bien_note', 'oublié après 6 mois');
update public.sec_incidents set decided_at = now(), status = 'ouvert' where ref = 'SIG-T34';
select th.check_true(th.f(1, 'vtc') like '5/1/0/88/%', 'un signalement non jugé ne compte pas');
select th.rides(16, 5, 'terminee');
select th.check_true(th.f(1, 'vtc') = '21/1/0/99/experimente,bien_note', 'plus de vingt courses : expérimenté');
select th.check_true(th.f(1, 'covoiturage') = '0/0/0/-/nouveau', 'chaque service a son indice');

-- qui voit quoi
create table th.ids (k text primary key, v uuid); grant all on th.ids to anon, authenticated;
insert into th.ids select 'ride', id from public.vtc_rides where driver_id = th.u(1)::uuid limit 1;
set role authenticated;
select th.as_user(th.u(2)); select th.check_true((select score = 99 and badges @> '{experimente}' from public.trust_rides(array[(select v from th.ids where k = 'ride')])), 'le passager voit l''indice de son chauffeur');
select th.as_user(th.u(5)); select th.check_true((select count(*) = 0 from public.trust_rides(array[(select v from th.ids where k = 'ride')])), 'pas une autre personne');
select th.check_true((select count(*) = 0 from public.trust_mine('fret')), 'service inconnu : rien');
select th.as_user(th.u(1)); select th.check_true((select done = 21 and dropped = 1 and score = 99 from public.trust_mine('vtc')), 'le chauffeur voit son détail');
select th.expect_error('select * from public.trust_facts(auth.uid(), ''vtc'')', 'permission denied', 'le calcul interne reste fermé');
reset role; set role anon; select th.as_user(null); select th.expect_error('select * from public.trust_mine(''vtc'')', 'permission denied', 'pas un visiteur');
reset role;

-- voyages avec un changement : San Pédro → Abidjan (autocar), puis Abidjan → Korhogo (covoiturage)
insert into public.bus_companies (id, owner_id, name) values (th.u(3)::uuid, th.u(3)::uuid, 'Compagnie Combo');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.u(3)::uuid, th.u(3)::uuid, 'CB34', 'Grand', 10, true);
create function th.bus(p_a text, p_b text, p_at timestamptz, p_h int) returns uuid language sql security definer as $$ insert into public.bus_departures (company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) values (th.u(3)::uuid, th.u(3)::uuid, p_a, p_b, p_at, p_at + make_interval(hours => p_h), 6000) returning id $$;
create function th.car(p_a text, p_b text, p_at timestamptz, p_stops text[]) returns uuid language sql security definer as $$ insert into public.carpool_trips (driver_id, origin, destination, departs_at, seats_total, price_fcfa, stops, meeting_point) values (th.u(5)::uuid, p_a, p_b, p_at, 3, 9000, p_stops, 'Gare centrale') returning id $$;
create function th.combo(p_a text, p_b text, p_d int) returns table (via text, s1 text, s2 text, wait_min int, total int, id1 uuid, id2 uuid) language sql security definer as $$ select via, s1, s2, wait_min, total_fcfa, id1, id2 from public.vis_combo(p_a, p_b, (now() at time zone 'Africa/Abidjan')::date + p_d) where company1 = 'Compagnie Combo' or company2 = 'Compagnie Combo' $$;
grant execute on all functions in schema th to anon, authenticated;
create function th.t(h int) returns timestamptz language sql stable as $$ select date_trunc('day', now()) + interval '25 days' + make_interval(hours => h) $$;
insert into th.ids select 'b1', th.bus('San Pédro', 'Abidjan', th.t(6), 6);
insert into th.ids select 'c1', th.car('Abidjan', 'Korhogo', th.t(15), '{}');
select th.as_user(null); set role anon;
select th.check_true((select count(*) = 1 and min(via) = 'Abidjan' and min(s1) = 'autocar' and min(s2) = 'covoiturage' and min(wait_min) = 180 and min(total) = 15000 from th.combo('San Pédro', 'Korhogo', 25)), 'un visiteur trouve le voyage en deux parties');
select th.check_true((select count(*) = 0 from th.combo('San Pédro', 'Korhogo', 24)), 'pas un autre jour');
select th.check_true((select count(*) = 0 from th.combo('San Pédro', 'San Pédro', 25)), 'jamais vers la même ville');
reset role;
update public.bus_departures set delay_min = 150 where id = (select v from th.ids where k = 'b1');
select th.check_true((select count(*) = 0 from th.combo('San Pédro', 'Korhogo', 25)), 'retard annoncé : moins d''une heure pour changer, plus proposé');
update public.bus_departures set delay_min = 0, sales_open = false where id = (select v from th.ids where k = 'b1');
select th.check_true((select count(*) = 0 from th.combo('San Pédro', 'Korhogo', 25)), 'vente suspendue : plus proposé');
update public.bus_departures set sales_open = true where id = (select v from th.ids where k = 'b1');
update public.carpool_trips set women_only = true where id = (select v from th.ids where k = 'c1');
select th.check_true((select count(*) = 0 from th.combo('San Pédro', 'Korhogo', 25)), 'trajet entre femmes : jamais montré ici');
update public.carpool_trips set women_only = false, departs_at = th.t(19) where id = (select v from th.ids where k = 'c1');
select th.check_true((select count(*) = 0 from th.combo('San Pédro', 'Korhogo', 25)), 'plus de six heures d''attente : pas proposé');
update public.carpool_trips set departs_at = th.t(15) where id = (select v from th.ids where k = 'c1');
insert into public.service_closures (service, reason, closed_by) values ('covoiturage', 'Essai', th.u(4)::uuid);
select th.check_true((select count(*) = 0 from th.combo('San Pédro', 'Korhogo', 25)), 'service suspendu : pas proposé');
delete from public.service_closures where service = 'covoiturage' and closed_by = th.u(4)::uuid;
select th.check_true((select count(*) = 1 from th.combo('San Pédro', 'Korhogo', 25)), 'de nouveau proposé');

-- pays
set role authenticated;
select th.as_user(th.u(2)); select th.expect_error('select * from public.pil_countries(current_date - 30, current_date)', '', 'pas un client');
select th.as_user(th.u(4));
select th.check_true((select count(*) = 6 from public.pil_countries(current_date - 30, current_date)), 'six pays');
select th.check_true((select sum(orders) from public.pil_countries(current_date - 30, current_date)) = (select sum(orders) from public.pil_services(current_date - 30, current_date)), 'total des pays = total des services');
select th.check_true((select sum(volume_fcfa) from public.pil_countries(current_date - 30, current_date)) = (select sum(volume_fcfa) from public.pil_services(current_date - 30, current_date)), 'même volume');
select th.check_true((select sum(margin_fcfa) from public.pil_countries(current_date - 30, current_date)) = (select sum(margin_fcfa) from public.pil_services(current_date - 30, current_date)), 'même marge');
select th.check_true((select accounts >= 5 and partners >= 3 from public.pil_countries(current_date - 30, current_date) where code = 'CI'), 'comptes et partenaires comptés par ville');
reset role; select th.as_user(null);
drop schema th cascade;
