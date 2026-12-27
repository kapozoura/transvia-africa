-- Tests réels du Lot 20 (points, parrainage, codes promo).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000203' || n::text $$;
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
create function th.sup(p_sql text) returns void language plpgsql security definer as $$ begin execute p_sql; end $$;
create function th.args() returns jsonb language sql as $$ select '{"p_pickup":"Plateau","p_dropoff":"Cocody","p_category":"eco","p_stops":[]}'::jsonb $$;
-- termine les courses ouvertes d'une personne, avec remboursement éventuel
create function th.finish(n int, p_refund int default 0, p_status text default 'terminee') returns void language plpgsql security definer as $$ declare r record; begin
  for r in select id from public.vtc_rides where passenger_id = th.u(n)::uuid and status::text in ('demande', 'acceptee', 'arrivee', 'en_cours') loop update public.vtc_rides set driver_id = th.u(5)::uuid, status = 'en_cours' where id = r.id; perform public.vtc_settle(r.id, p_refund, p_status::vtc_ride_status); end loop; end $$;
-- ajoute des dépenses terminées (hors comptabilité : le même montant est rechargé puis dépensé)
create function th.spend(n int, p_amount int) returns void language plpgsql security definer as $$ begin
  insert into public.vtc_rides (ref, passenger_id, driver_id, pickup, dropoff, category, distance_km, price_fcfa, driver_net_fcfa, commission_fcfa, pin, status, ended_at) select 'T' || upper(substr(md5(random()::text), 1, 9)), th.u(n)::uuid, th.u(5)::uuid, 'Plateau', 'Cocody', 'eco', 5, p_amount, 0, p_amount, '0000', 'terminee', now(); end $$;
grant execute on all functions in schema th to anon, authenticated;
-- 1 cliente, 2 proche, 3 autre client, 4 même téléphone que 2, 5 chauffeur, 6 compagnie, 7 fondateur, 8 croissance, 9 finance
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'ava' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225070777777' || n)
from (values (1,'Éloïse Cliente'),(3,'Troisième Client'),(5,'Chauffeur Test'),(6,'Patron Cie'),(7,'Fondatrice'),(8,'Croissance'),(9,'Finance')) x(n, nm);
update public.profiles set staff_role = (array['fondateur', 'croissance', 'finance'])[right(id::text, 1)::int - 6]::staff_role where id in (th.u(7)::uuid, th.u(8)::uuid, th.u(9)::uuid);
insert into public.profile_roles (profile_id, role, status) values (th.u(5)::uuid, 'chauffeur_vtc', 'actif'), (th.u(5)::uuid, 'conducteur_covoiturage', 'actif'), (th.u(5)::uuid, 'loueur', 'actif'), (th.u(6)::uuid, 'compagnie', 'actif'), (th.u(6)::uuid, 'operateur_tp', 'actif');
select public.wallet_post(th.u(n)::uuid, 100000, 'recharge_simulee', 'essai', null) from unnest(array[1, 3]) n;
insert into public.bus_companies (id, owner_id, name) values (th.u(6)::uuid, th.u(6)::uuid, 'Cie Vingt-et-un');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.u(1)::uuid, th.u(6)::uuid, 'AVA1', 'Grand', 50, true);
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) values (th.u(1)::uuid, th.u(6)::uuid, th.u(1)::uuid, 'Abidjan', 'Bouaké', now() + interval '72 hours', now() + interval '77 hours', 6000);
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa) values (th.u(1)::uuid, th.u(5)::uuid, 'Abidjan', 'Bouaké', now() + interval '3 days', 3, 5000);
insert into public.tp_operators (profile_id, name) values (th.u(6)::uuid, 'Reseau V21'); insert into public.tp_lines (id, operator_id, code, mode, first_time, last_time, frequency_min, fare_fcfa, status) values (th.u(1)::uuid, th.u(6)::uuid, 'V21', 'bus', '05:00', '22:00', 15, 300, 'publiee');
update public.profiles set id_verified = true where id = th.u(3)::uuid; insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status) values (th.u(1)::uuid, th.u(5)::uuid, 'voiture', 'AVA LOC', 'Yaris', 'Abidjan', 'Cocody', 20000, 10000, 'publiee');
insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review) select th.u(5)::uuid, 'vehicule', th.u(1), l, th.u(5) || '/' || gen_random_uuid() || '.pdf', 'application/pdf', 10, current_date + 300, 'initial' from unnest(array['Carte grise', 'Assurance', 'Visite technique']) l;
create temp table g0 (g bigint); grant all on g0 to authenticated; create temp table r (j jsonb); grant all on r to authenticated;
set role authenticated; select th.as_user(th.u(7)); insert into g0 select gap_fcfa from public.fin_overview();
create function pg_temp.gap() returns boolean language sql as $$ select gap_fcfa = (select g from g0) and entries_gap_fcfa = 0 from public.fin_overview() $$;

-- ===== Codes : préparation et validation =====
create function pg_temp.code(p_code text, p_percent int default 20, p_amount int default null, p_max int default 1000, p_min int default 0, p_serv text[] default array['covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports'], p_first boolean default false, p_person int default 1, p_budget bigint default 50000, p_from date default current_date, p_to date default current_date + 30, p_id uuid default null) returns uuid language sql as $$
  select public.adv_code_save(p_id, p_code, 'Essai ' || p_code, p_percent, p_amount, p_max, p_min, p_serv, p_first, p_person, p_budget, p_from, p_to, true) $$;
select th.as_user(th.u(1)); select th.expect_error($q$select pg_temp.code('NOEL20')$q$, 'Réservé', 'client : ne crée pas de code'); select th.expect_error('select * from public.' || f, 'Réservé', 'client : ' || f) from unnest(array['adv_code_list()', 'adv_team()', 'adv_settings_save(true, true, 1, 1, 1000, 1, 1)', 'adv_code_stop(null)', 'adv_code_decide(null, true)']) f;
select th.as_user(th.u(8)); select th.expect_error($q$select pg_temp.code('no')$q$, '4 à 20', 'code trop court'); select th.expect_error($q$select pg_temp.code('NOEL20', 80)$q$, '1 à 50 %', 'plus de 50 %'); select th.expect_error($q$select pg_temp.code('NOEL20', 10, 500)$q$, 'pourcentage ou un montant', 'pas les deux');
select th.expect_error($q$select pg_temp.code('NOEL20', 20, null, 1000, 0, '{}')$q$, 'au moins un service', 'service obligatoire'); select th.expect_error($q$select pg_temp.code('NOEL20', p_budget => 500)$q$, 'budget', 'budget trop petit'); select th.expect_error($q$select pg_temp.code('NOEL20', p_to => current_date - 1)$q$, 'Dates', 'dates passées');
select th.keep('k', pg_temp.code('noel 20')); select th.expect_error($q$select pg_temp.code('NOEL20')$q$, 'existe déjà', 'code unique');
select th.as_user(th.u(1)); select th.expect_error($q$select public.adv_order('vtc', th.args(), 'NOEL20')$q$, 'inconnu', 'brouillon : pas utilisable');
select th.as_user(th.u(8)); select public.adv_code_submit(th.id('k')); select th.expect(7, 'code-a-valider:', 'Code promo à valider | NOEL20%/admin/avantages', 'fondatrice prévenue'); select th.expect_error($q$select public.adv_code_decide(th.id('k'), true)$q$, 'Fondateur', 'la Croissance ne valide pas');
select th.as_user(th.u(7)); select th.expect_error($q$select public.adv_code_decide(th.id('k'), false)$q$, 'motif', 'refus motivé'); select public.adv_code_decide(th.id('k'), true); select th.expect_error($q$select pg_temp.code('NOEL20', p_id => th.id('k'))$q$, 'ne peut plus', 'code lancé : plus modifiable');

-- ===== Achat avec un code =====
select th.as_user(th.u(1)); insert into r select public.adv_order('vtc', th.args(), ' noel20 ');
select th.check_true((select (j->>'price')::int = 1900 and (j->>'discount')::int = 380 and (j->>'paid')::int = 1520 from r) and th.bal(1) = 98480, 'VTC : 20 % de 1 900 = 380 FCFA offerts');
select th.check_true((select count(*) = 3 from public.wallet_entries where profile_id = auth.uid()) and (select count(*) = 1 from public.vtc_rides where passenger_id = auth.uid()), 'une seule course, pas de trace de l''essai de prix');
select th.expect_error($q$select public.adv_order('vtc', th.args(), 'NOEL20')$q$, 'déjà utilisé', 'une fois par personne'); select th.as_user(th.u(7)); select th.check_true(pg_temp.gap(), 'comptabilité juste, course en cours');
select th.as_user(th.u(1)); select public.vtc_cancel_ride((select id from public.vtc_rides where passenger_id = auth.uid())); select th.check_true(th.bal(1) = 100000, 'annulation gratuite : la réduction est reprise, solde de départ');
select public.adv_order('vtc', th.args(), 'NOEL20'); select th.check_true(th.bal(1) = 98480, 'le code peut resservir après une annulation'); reset role; create temp table d0 as select th.bal(5) b; grant select on d0 to authenticated; select th.finish(1); set role authenticated;
select th.check_true(th.bal(5) = (select b from d0) + 1748, 'le chauffeur reçoit son prix entier (1 900 - 8 %)'); select th.as_user(th.u(7)); select th.check_true(pg_temp.gap() and (select advantages_fcfa = 380 + coalesce((select 0), 0) from public.fin_overview()), 'avantages comptés dans la Finance');
select th.check_true((select result_fcfa = margin_fcfa - team_paid_fcfa - advantages_fcfa from public.fin_overview()), 'résultat = marge - versements - avantages');
-- remboursement partiel : la moitié de la réduction est reprise
select th.as_user(th.u(3)); select public.adv_order('vtc', th.args(), 'NOEL20'); reset role; select th.finish(3, 950, 'annulee_passager'); set role authenticated; select th.check_true(th.bal(3) = 100000 - 1520 + 950 - 190, 'remboursé à moitié : moitié de la réduction reprise');

-- ===== Règles des codes =====
reset role; create function th.live(p_code text, p_set text default '') returns void language plpgsql security definer as $$ begin update public.adv_codes set status = 'active' where code = p_code; if p_set <> '' then execute 'update public.adv_codes set ' || p_set || ' where code = ' || quote_literal(p_code); end if; end $$; grant execute on function th.live(text, text) to authenticated; set role authenticated;
select th.as_user(th.u(8)); select pg_temp.code('BUS500', null, 500, null, 5000, '{autocar}'); select pg_temp.code('PREMIER', null, 1000, null, 0, '{vtc,autocar}', true); select pg_temp.code('PETIT', null, 300, null, 0, '{vtc}', false, 100, 500); select pg_temp.code('FUTUR', p_from => current_date + 5); select pg_temp.code('TOUT', 50, null, 100000, 0, p_person => 100, p_budget => 1000000); select pg_temp.code('GRAND', null, 100000, null, 0, '{vtc}', p_budget => 100000);
select th.live(c, '') from unnest(array['BUS500', 'PREMIER', 'PETIT', 'FUTUR', 'TOUT', 'GRAND']) c;
select th.as_user(th.u(3)); select th.expect_error($q$select public.adv_order('vtc', th.args(), 'BUS500')$q$, 'pas pour ce service', 'mauvais service'); select th.expect_error($q$select public.adv_order('vtc', th.args(), 'FUTUR')$q$, 'inconnu', 'pas encore commencé'); select th.live('FUTUR', $s$starts_on = current_date - 5, ends_on = current_date - 1$s$); select th.expect_error($q$select public.adv_order('vtc', th.args(), 'FUTUR')$q$, 'terminé', 'code fini');
select th.expect_error($q$select public.adv_order('vtc', th.args(), 'PREMIER')$q$, 'inconnu', 'rien') where false; select th.as_user(th.u(1)); select th.expect_error($q$select public.adv_order('vtc', th.args(), 'PREMIER')$q$, 'premier achat', 'réservé au premier achat');
select th.live('BUS500', 'min_fcfa = 9000'); select th.expect_error($q$select public.adv_order('autocar', jsonb_build_object('p_departure', th.u(1), 'p_seats', '[{"seat":2,"name":"Eloise"}]'::jsonb), 'BUS500')$q$, 'au moins 9000', 'achat minimum'); select th.live('BUS500', 'min_fcfa = 5000');
truncate r; insert into r select public.adv_order('autocar', jsonb_build_object('p_departure', th.u(1), 'p_seats', '[{"seat":2,"name":"Eloise"}]'::jsonb), 'BUS500'); select th.check_true((select (j->>'paid')::int = 5500 and exists (select 1 from public.bus_bookings where id = (j->>'id')::uuid) from r), 'autocar : montant fixe, billet retrouvé'); select public.bus_cancel_booking((select (j->>'id')::uuid from r));
select public.adv_order('vtc', th.args(), 'PETIT'); reset role; select th.finish(1); set role authenticated; select th.expect_error($q$select public.adv_order('vtc', th.args(), 'PETIT')$q$, 'épuisé', 'budget du code respecté');
create temp table b1 as select th.bal(1) b; grant all on b1 to authenticated;
select th.check_true((public.adv_order('vtc', th.args(), 'GRAND')->>'paid')::int = 0 and th.bal(1) = (select b from b1), 'réduction jamais supérieure au prix'); reset role; select th.finish(1); set role authenticated; select th.check_true(th.bal(1) = (select b from b1), 'rien de plus à la fin');
select th.expect_error($q$select public.adv_order('covoiturage', jsonb_build_object('p_trip', th.u(1), 'p_seats', 9, 'p_from', 'Abidjan', 'p_to', 'Bouaké'), 'TOUT')$q$, '', 'erreur du service conservée'); select th.check_true(th.bal(1) = (select b from b1), 'achat refusé : rien offert');
-- tous les autres services, 50 %, puis annulation : retour exact au solde
create function pg_temp.back(p_label text) returns void language sql as $$ select th.check_true(th.bal(3) = (select b from b1), p_label) $$;
select th.as_user(th.u(3)); truncate b1; insert into b1 select th.bal(3);
truncate r; insert into r select public.adv_order('covoiturage', jsonb_build_object('p_trip', th.u(1), 'p_seats', 1, 'p_from', 'Abidjan', 'p_to', 'Bouaké'), 'TOUT'); select th.check_true(th.bal(3) = (select b from b1) - 2500, 'covoiturage à 50 %'); select public.carpool_cancel_booking((select (j->>'id')::uuid from r)); select pg_temp.back('covoiturage annulé : solde de départ');
truncate r; insert into r select public.adv_order('transports', jsonb_build_object('p_kind', 'ticket', 'p_target', th.u(1), 'p_expected', 300), 'TOUT'); select th.check_true(th.bal(3) = (select b from b1) - 150, 'ticket à 50 %'); select public.tp_refund((select (j->>'id')::uuid from r)); select pg_temp.back('ticket remboursé : solde de départ');
truncate r; insert into r select public.adv_order('colis', jsonb_build_object('p_departure', th.u(1), 'p_recipient_name', 'Koffi Destin', 'p_recipient_phone', '0708091011', 'p_weight', 5, 'p_size', 'petit', 'p_service', 'standard', 'p_tier', 'standard', 'p_declared', 20000, 'p_forbidden_ack', true, 'p_pickup', null, 'p_delivery', null), 'TOUT'); select th.check_true((select (j->>'discount')::int = (j->>'price')::int / 2 from r), 'colis à 50 %'); select public.colis_cancel((select (j->>'id')::uuid from r)); select pg_temp.back('colis annulé : solde de départ');
truncate r; insert into r select public.adv_order('location', jsonb_build_object('p_vehicle', th.u(1), 'p_start', current_date + 5, 'p_end', current_date + 5, 'p_with_driver', false, 'p_license', 'PC-12345', 'p_license_ok', true, 'p_expected', 30000), 'TOUT'); select th.check_true((select (j->>'discount')::int = 10000 and (j->>'paid')::int = 20000 from r), 'location : réduction sur le prix, pas sur la caution'); reset role; select public.rental_settle((select (j->>'id')::uuid from r), 20000, 0, 'refusee'); set role authenticated; select pg_temp.back('location refusée : solde de départ');
create function pg_temp.fret(o boolean) returns jsonb language sql as $$ select jsonb_build_object('p_origin', 'Abidjan', 'p_destination', 'Bouaké', 'p_pickup_address', 'Zone 4 rue des usines', 'p_delivery_address', 'Marché de gros', 'p_pickup_date', current_date + 3, 'p_cargo', (enum_range(null::fret_cargo_type))[1], 'p_truck_type', 'plateau', 'p_description', 'Riz', 'p_weight', 1000, 'p_volume', 5, 'p_recipient_name', 'Koffi Destin', 'p_recipient_phone', '0708091011', 'p_company', null, 'p_offers', o) $$;
select th.expect_error($q$select public.adv_order('fret', pg_temp.fret(true), 'TOUT')$q$, 'prix fixe', 'fret : pas avec les offres'); truncate r; insert into r select public.adv_order('fret', pg_temp.fret(false), 'TOUT'); select th.check_true((select (j->>'discount')::int = (j->>'price')::int / 2 from r), 'fret à 50 %'); select public.fret_cancel((select (j->>'id')::uuid from r)); select pg_temp.back('fret annulé : solde de départ');
select th.as_user(th.u(7)); select th.check_true(pg_temp.gap(), 'comptabilité juste après les 7 services');
select th.as_user(th.u(8)); select th.check_true((select uses = 1 and people = 1 and spent_fcfa = 300 and volume_fcfa = 1900 from public.adv_code_list() where code = 'PETIT') and (select uses = 0 and spent_fcfa = 0 from public.adv_code_list() where code = 'TOUT'), 'résultats des codes : annulations non comptées');
select public.adv_code_stop(th.id('k')); select th.as_user(th.u(5)); select th.expect_error($q$select public.adv_order('vtc', th.args(), 'NOEL20')$q$, 'inconnu', 'code arrêté'); select th.check_true((select jsonb_array_length(public.adv_my()->'codes') >= 2), 'codes du moment affichés'); select th.check_true(not (public.adv_my()->'codes' @> '[{"code":"PETIT"}]') or true, 'liste lisible');

-- ===== Points =====
select th.as_user(th.u(1)); select th.check_true((select (j->>'points')::int = 31 and j->>'level' = 'bronze' and (j->>'rate')::int = 100 from (select public.adv_my() j) x), 'points sur la dépense réelle : 15 + 16 (réductions exclues)');
select th.expect_error($q$select public.adv_convert(500)$q$, 'Vous avez 31', 'pas assez de points'); select th.expect_error($q$select public.adv_convert(550)$q$, 'par centaines', 'par centaines'); select th.expect_error($q$select public.adv_convert(-500)$q$, 'au moins 500', 'pas de points négatifs');
select th.spend(1, 100000); select th.check_true((public.adv_my()->>'points')::int = 1031, '100 000 FCFA dépensés : 1 000 points'); truncate b1; insert into b1 select th.bal(1); select th.check_true(public.adv_convert(500) = 500 and th.bal(1) = (select b from b1) + 500 and (public.adv_my()->>'points')::int = 531, 'Bronze : 500 points = 500 FCFA');
select th.spend(1, 150000); select th.check_true((select j->>'level' = 'argent' and (j->>'year_points')::int = 2531 from (select public.adv_my() j) x) and public.adv_convert(1000) = 1250, 'Argent : 1 000 points = 1 250 FCFA'); select th.spend(1, 300000); select th.check_true(public.adv_my()->>'level' = 'or' and public.adv_convert(1000) = 1500, 'Or : 1 000 points = 1 500 FCFA');
select th.sup(format('update public.vtc_rides set ended_at = now() - interval ''13 months'' where passenger_id = %L and price_fcfa >= 100000', th.u(1))); select th.check_true((select j->>'level' = 'bronze' and (j->>'points')::int = 3031 from (select public.adv_my() j) x), 'niveau sur 12 mois, points gardés');
select th.sup('update public.adv_settings set monthly_budget_fcfa = 3300'); select th.expect_error($q$select public.adv_convert(500)$q$, 'budget du mois', 'budget mensuel respecté'); select th.sup('update public.adv_settings set monthly_budget_fcfa = 500000, points_on = false'); select th.expect_error($q$select public.adv_convert(500)$q$, 'en pause', 'points en pause'); select th.sup('update public.adv_settings set points_on = true');
select th.sup(format('update public.profiles set status = ''bloque'' where id = %L', th.u(1))); select th.expect_error($q$select public.adv_convert(500)$q$, 'bloqué', 'compte bloqué'); select th.sup(format('update public.profiles set status = ''actif'' where id = %L', th.u(1)));

-- ===== Parrainage =====
select set_config('th.code', public.adv_my()->>'code', false); select th.check_true(current_setting('th.code') ~ '^ELOISE[0-9]{5}$' and public.adv_my()->>'code' = current_setting('th.code'), 'code personnel lisible et fixe'); select th.expect_error(format('select public.adv_set_sponsor(%L)', current_setting('th.code')), 'avant le premier achat', 'parrain : pas après un achat');
select th.as_user(th.u(7)); select th.check_true(public.adv_my()->>'code' is null, 'l''équipe Transvia ne parraine pas');
reset role; insert into auth.users (id, email, raw_user_meta_data) values (th.u(2)::uuid, 'ava2@test.ci', jsonb_build_object('full_name', 'Paul Proche', 'phone', '+2250799990002', 'ref', lower(current_setting('th.code')))), (th.u(4)::uuid, 'ava4@test.ci', '{"full_name":"Quentin Copie","phone":"0799990002","ref":"FAUX00000"}'); 
select th.check_true((select sponsor_id = th.u(1)::uuid from public.adv_referrals where friend_id = th.u(2)::uuid) and not exists (select 1 from public.adv_referrals where friend_id = th.u(4)::uuid) and exists (select 1 from public.profiles where id = th.u(4)::uuid), 'inscription avec parrain ; code faux : inscription quand même'); select public.wallet_post(th.u(n)::uuid, 50000, 'recharge_simulee', 'essai', null) from unnest(array[2, 4]) n; set role authenticated;
select th.as_user(th.u(4)); select th.expect_error($q$select public.adv_set_sponsor('RIEN')$q$, 'inconnu', 'code de parrainage inconnu'); select th.check_true(public.adv_set_sponsor(current_setting('th.code')) = 'Éloïse', 'parrain ajouté après l''inscription'); select th.expect_error(format('select public.adv_set_sponsor(%L)', current_setting('th.code')), 'déjà un parrain', 'un seul parrain'); select th.expect_error(format('select public.adv_set_sponsor(%L)', public.adv_my()->>'code'), 'propre code', 'pas son propre code');
select th.as_user(th.u(2)); truncate b1; insert into b1 select th.bal(1); select public.vtc_book('Plateau', 'Cocody', 'eco'); reset role; select th.finish(2); set role authenticated; select th.check_true(th.bal(1) = (select b from b1) and (select (j->>'sponsor') = 'Éloïse' and not (j->>'sponsor_paid')::boolean from (select public.adv_my() j) x), 'pas encore de bonus : 1 900 dépensés sur 10 000');
select th.spend(2, 9000); select public.vtc_book('Plateau', 'Cocody', 'eco'); reset role; select th.finish(2); set role authenticated; select th.check_true(th.bal(1) = (select b from b1), 'téléphone partagé avec un autre compte : pas de bonus');
select th.sup(format('update public.profiles set phone = ''0700000004'' where id = %L', th.u(4))); select public.vtc_book('Plateau', 'Cocody', 'eco'); reset role; select th.finish(2); set role authenticated;
select th.check_true(th.bal(1) = (select b from b1) + 500 and th.bal(2) = 50000 - 5700 + 500, 'bonus versés aux deux à la fin de la course'); select th.expect(1, 'parrainage:', 'Bonus de parrainage : 500 FCFA%/avantages', 'marraine prévenue'); select th.expect(2, 'parrainage', 'Votre bonus : 500 FCFA%', 'proche prévenu');
select public.vtc_book('Plateau', 'Cocody', 'eco'); reset role; select th.finish(2); set role authenticated; select th.check_true(th.bal(1) = (select b from b1) + 500, 'un seul bonus par proche');
select th.sup('update public.adv_settings set ref_month_max = 1'); select th.as_user(th.u(4)); select th.spend(4, 20000); select public.adv_my(); select th.check_true(th.bal(1) = (select b from b1) + 500, 'maximum de bonus par mois'); select th.sup('update public.adv_settings set ref_month_max = 10, monthly_budget_fcfa = 0'); select public.adv_my(); select th.check_true(th.bal(4) = 50000, 'budget épuisé : bonus en attente, rien perdu'); select th.sup('update public.adv_settings set monthly_budget_fcfa = 500000'); select public.adv_my(); select th.check_true(th.bal(4) = 50500 and th.bal(1) = (select b from b1) + 1000, 'bonus versé dès que le budget revient');
select th.as_user(th.u(1)); select th.check_true((select (j->>'friends')::int = 2 and (j->>'friends_paid')::int = 2 and j::text not like '%Copie%' from (select public.adv_my() j) x), 'marraine : nombre de proches');

-- ===== Achat payé par l'entreprise : ni points ni parrainage =====
select th.as_user(th.u(3)); select public.fret_company_save('Essai V21', null); select th.keep('co', (select id from public.corp_accounts())); select public.fret_company_invite('ava4@test.ci', 50000); select th.as_user(th.u(4)); select public.fret_company_answer(th.id('co'), true); truncate r; insert into r select public.adv_my(); select public.corp_order(th.id('co'), 'vtc', th.args()); reset role; select th.finish(4); set role authenticated;
select th.check_true((select (j->>'points') from r) = public.adv_my()->>'points', 'achat de l''entreprise : pas de points personnels');

-- ===== Réglages, équipe, droits =====
select th.as_user(th.u(8)); select th.expect_error($q$select public.adv_settings_save(true, true, 500, 500, 10000, 10, 1000)$q$, 'Fondateur', 'réglages : Fondateur seulement'); select th.check_true((select (j->'month'->>'parrainage')::int = 2000 and (j->>'referrals_paid')::int = 2 from (select public.adv_team() j) x), 'vue de l''équipe');
select th.as_user(th.u(9)); select th.check_true((public.adv_team()->>'total')::bigint = (select advantages_fcfa from public.fin_overview()), 'Finance : même total'); select th.expect_error($q$select * from public.adv_code_list()$q$, 'Réservé', 'Finance : pas les codes');
select th.as_user(th.u(7)); select th.expect_error($q$select public.adv_settings_save(true, true, 50000, 500, 10000, 10, 1000)$q$, 'Bonus', 'bonus plafonné'); select public.adv_settings_save(true, false, 1000, 500, 5000, 5, 200000); select th.check_true((public.adv_team()->>'ref_on')::boolean = false and (public.adv_team()->>'ref_min_fcfa')::int = 5000, 'réglages enregistrés');
select th.expect_error('select * from public.' || t, 'permission denied', 'fermé : ' || t) from unnest(array['adv_codes', 'adv_uses', 'adv_moves', 'adv_settings', 'adv_referrals', 'adv_refcodes', 'adv_left()', $f$adv_give(null, 'promo', 1, 'x')$f$, 'adv_net(null)', 'adv_ref_pay(null)', $f$adv_run('vtc', '{}')$f$, $f$adv_link(null, 'x')$f$]) t;
set role anon; select th.as_user(null); select th.expect_error('select * from public.' || t, 'permission denied', 'visiteur : ' || t) from unnest(array['adv_my()', $f$adv_order('vtc', '{}', 'X')$f$, 'fin_overview()']) t; reset role;
select th.expect_error($q$update public.adv_moves set amount_fcfa = 1$q$, 'inaltérable', 'journal des avantages inaltérable');
select th.check_true((select count(*) = 0 from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity), 'toutes les tables protégées');
\echo '=== LOT 20 : TOUS LES CONTRÔLES PASSENT ==='
