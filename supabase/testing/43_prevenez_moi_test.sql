-- Tests réels du Lot 48 (prévenez-moi).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000480' || n::text $$;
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
create function th.trip(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004820' || lpad(n::text, 2, '0'))::uuid $$;
create function th.sweep() returns int language plpgsql security definer as $$ declare v int; begin perform set_config('request.jwt.claim.sub', '', false); perform set_config('transvia.tick', 'on', true); v := public.wish_sweep(); perform set_config('transvia.tick', '', true); return v; end $$;
create function th.go(p text) returns void language plpgsql security definer as $$ begin set local session_replication_role = replica; execute p; set local session_replication_role = origin; end $$;
create function th.dep(n int, p_from text, p_to text, p_at timestamptz) returns void language plpgsql security definer as $$ begin set local session_replication_role = replica;
  insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa, status) values (th.trip(n), th.trip(90), th.trip(91), p_from, p_to, p_at, p_at + interval '5 hours', 5000, 'programme'); set local session_replication_role = origin; end $$;
grant execute on all functions in schema th to anon, authenticated; revoke execute on function th.sweep(), th.go(text), th.dep(int, text, text, timestamptz) from anon, authenticated, public;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'envie' || n || '@test.ci', jsonb_build_object('full_name', 'Envie ' || n, 'phone', '+225072244000' || n) from generate_series(1, 6) n;
delete from public.trip_wishes; select th.go('delete from public.bus_departures'); select th.go('delete from public.carpool_trips'); select th.go('update public.rental_vehicles set available = false');
-- 1 et 2 clients ; 3 patron de la compagnie ; 4 conducteur ; 5 loueur ; 6 fondateur.
set session_replication_role = replica;
insert into public.bus_companies (id, owner_id, name, phone) values (th.trip(90), th.u(3)::uuid, 'Cie Envie', '+2250700000001'); insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.trip(91), th.trip(90), 'EN-1', 'Car', 50, true);
insert into public.profile_roles (profile_id, role, status) values (th.u(3)::uuid, 'compagnie', 'actif'), (th.u(4)::uuid, 'conducteur_covoiturage', 'actif'), (th.u(5)::uuid, 'loueur', 'actif');
update public.profiles set staff_role = null where staff_role = 'croissance'; update public.profiles set staff_role = 'croissance' where id = th.u(6)::uuid;
set session_replication_role = origin;
create function th.day(n int) returns date language sql stable as $$ select ((now() at time zone 'Africa/Abidjan')::date + n) $$; grant execute on function th.day(int) to anon, authenticated;
-- Enregistrer
set role anon; select th.as_user(null); select th.expect_error('select public.wish_save(''trajet'', ''Abidjan'', ''Bouaké'')', 'permission denied', 'visiteur refusé');
set role authenticated; select th.as_user(th.u(1));
select th.expect_error('select public.wish_save(''trajet'', ''Abidjan'', ''Abidjan'')', 'deux villes', 'même ville'); select th.expect_error('select public.wish_save(''trajet'', ''Abidjan'', ''Paris'')', 'ville de la liste', 'ville inconnue'); select th.expect_error('select public.wish_save(''trajet'', ''Abidjan'', ''Dakar'')', 'ville de la liste', 'pays fermé'); select th.expect_error('select public.wish_save(''trajet'', ''Abidjan'', null)', 'ville de la liste', 'arrivée vide'); select th.expect_error('select public.wish_save(null, ''Abidjan'', ''Bouaké'')', 'inconnue', 'genre vide');
select th.expect_error('select public.wish_save(''trajet'', ''Abidjan'', ''Bouaké'', th.day(-1))', '6 mois', 'jour passé'); select th.expect_error('select public.wish_save(''trajet'', ''Abidjan'', ''Bouaké'', th.day(200))', '6 mois', 'trop loin'); select th.expect_error('select public.wish_save(''location'', ''Abidjan'', null, th.day(5), th.day(3))', '6 mois', 'fin avant début'); select th.expect_error('select public.wish_save(''location'', ''Abidjan'')', '6 mois', 'location sans dates');
select th.check_true(public.wish_save('trajet', 'Abidjan', 'Bouaké') = public.wish_save('trajet', 'Abidjan', 'Bouaké'), 'même recherche : une seule fois'); select public.wish_save('trajet', 'Abidjan', 'Bouaké', th.day(3));
select th.check_true((select count(*) = 2 and bool_and(matches = 0) from public.wish_mine()), 'mes recherches'); select th.expect_error('select * from public.trip_wishes', 'permission denied', 'table fermée'); select th.expect_error('select public.wish_sweep()', 'permission denied', 'vérification fermée');
-- Prévenir
reset role; select th.check_true(th.sweep() = 0, 'rien à annoncer'); select th.expect_error('select public.wish_sweep()', 'automatiques', 'jamais hors des tâches automatiques');
select th.dep(1, 'Bouaké', 'Abidjan', now() + interval '1 day'); select th.check_true(th.sweep() = 0, 'sens inverse : rien');
select th.dep(2, 'Abidjan', 'Bouaké', now() + interval '1 day'); select th.check_true(th.sweep() = 1, 'un départ : la recherche sans date est prévenue, pas celle du jour 3');
select th.check_true(th.n('public.notifications where title = ''Un départ correspond à votre recherche'' and link = ''/prevenez-moi'' and profile_id = ''' || th.u(1) || '''') = 1, 'notification reçue'); select th.check_true(th.sweep() = 0, 'pas deux fois pour le même départ');
select th.dep(3, 'Abidjan', 'Bouaké', (th.day(3) + time '09:00') at time zone 'Africa/Abidjan'); select th.check_true(th.sweep() = 1, 'le bon jour : la deuxième est prévenue, la première attend');
update public.trip_wishes set told_at = now() - interval '21 hours'; select th.check_true(th.sweep() = 1, 'le lendemain : la première est prévenue du nouveau départ'); update public.trip_wishes set told_at = now() - interval '21 hours'; select th.check_true(th.sweep() = 0, 'sans nouveauté : rien');
set role authenticated; select th.as_user(th.u(1)); select th.check_true((select max(matches) = 2 from public.wish_mine()), 'offres du moment comptées');
select th.as_user(th.u(2)); select public.wish_save('trajet', 'Abidjan', 'Bouaké'); reset role; select th.check_true(th.sweep() = 0, 'ce qui existait déjà n''est pas annoncé');
-- Place libérée
select th.go('update public.bus_departures set status = ''annule'''); set role authenticated; select th.as_user(th.u(2)); select public.wish_save('trajet', 'Abidjan', 'Korhogo'); reset role; select th.dep(4, 'Abidjan', 'Korhogo', now() + interval '2 days'); select th.go('update public.bus_departures set sales_open = false where id = th.trip(4)'); select th.check_true(th.sweep() = 0, 'vente fermée : rien'); select th.go('update public.bus_departures set sales_open = true where id = th.trip(4)'); select th.check_true(th.sweep() = 1, 'vente rouverte : prévenu');
-- Ses propres offres, covoiturage par étape, trajets réservés
set role authenticated; select th.as_user(th.u(3)); select public.wish_save('trajet', 'Yamoussoukro', 'Bouaké'); select th.as_user(th.u(4)); select public.wish_save('trajet', 'Yamoussoukro', 'Bouaké'); reset role;
select th.go(format('insert into public.carpool_trips (id, driver_id, origin, destination, stops, departs_at, seats_total, price_fcfa, women_only) values (%L, %L, ''Abidjan'', ''Bouaké'', ''{Yamoussoukro}'', now() + interval ''1 day'', 3, 5000, true)', th.trip(5), th.u(4))); select th.check_true(th.sweep() = 0, 'trajet entre femmes : pas annoncé à tous');
select th.go('update public.carpool_trips set women_only = false'); select th.sweep(); select th.check_true(th.n('public.notifications where topic like ''offres:%'' and body like ''Yamoussoukro → Bouaké%'' and profile_id = ''' || th.u(3) || '''') = 1 and th.n('public.notifications where topic like ''offres:%'' and body like ''Yamoussoukro → Bouaké%'' and profile_id = ''' || th.u(4) || '''') = 0, 'covoiturage par étape : annoncé, mais pas au conducteur lui-même');
select th.dep(6, 'Yamoussoukro', 'Bouaké', now() + interval '1 day'); update public.trip_wishes set told_at = null; select th.sweep(); select th.check_true(th.n('public.notifications where topic like ''offres:%'' and body like ''Yamoussoukro → Bouaké%'' and profile_id = ''' || th.u(4) || '''') = 1 and (select told_at is null from public.trip_wishes where profile_id = th.u(3)::uuid), 'autocar : annoncé au conducteur, pas au patron de la compagnie'); update public.trip_wishes set told_at = now();
-- Location
set role authenticated; select th.as_user(th.u(2)); select public.wish_save('location', 'Bouaké', null, th.day(5), th.day(7)); select th.as_user(th.u(5)); select public.wish_save('location', 'Bouaké', null, th.day(5), th.day(7)); reset role;
select th.go(format('insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status) values (%L, %L, ''voiture'', ''EN-LOC-1'', ''Yaris'', ''Bouaké'', ''Centre'', 20000, 0, ''en_validation'')', th.trip(7), th.u(5))); select th.check_true(th.sweep() = 0, 'véhicule pas encore validé : rien');
select th.go('update public.rental_vehicles set status = ''publiee'' where id = th.trip(7)'); insert into public.rental_blocks (vehicle_id, start_date, end_date) values (th.trip(7), th.day(6), th.day(6)); select th.check_true(th.sweep() = 0, 'bloqué à ces dates : rien'); delete from public.rental_blocks where vehicle_id = th.trip(7); select th.check_true(th.sweep() = 1, 'véhicule libre : client prévenu, pas le loueur');
select th.check_true(th.n('public.notifications where title = ''Un véhicule à louer correspond à votre recherche'' and body like ''Bouaké, du %''') = 1, 'texte de la location');
-- Équipe
set role authenticated; select th.as_user(th.u(1)); select th.expect_error('select * from public.wish_demand()', 'équipe', 'demande : réservée à l''équipe'); select th.as_user(th.u(6)); select th.check_true((select waiting = 2 and offers = 0 from public.wish_demand() where origin = 'Abidjan' and destination = 'Bouaké' and kind = 'trajet') is not null, 'demande par trajet, sans nom'); select th.check_true((select waiting = 2 from public.wish_demand() where origin = 'Abidjan' and destination = 'Bouaké'), 'une personne comptée une fois');
-- Retirer, limites, fin
select th.as_user(th.u(2)); select public.wish_remove(id) from (select * from public.wish_mine()) x; select th.check_true((select count(*) = 0 from public.wish_mine()), 'recherches retirées'); select public.wish_save('trajet', 'Abidjan', 'Bouaké', th.day(n)) from generate_series(1, 10) n; select th.expect_error('select public.wish_save(''trajet'', ''Bouaké'', ''Abidjan'')', '10 recherches', 'dix au plus');
select th.as_user(th.u(1)); select public.wish_remove((select id from public.wish_mine() limit 0)); reset role; select th.check_true(th.n('public.trip_wishes where profile_id = ''' || th.u(1) || '''') = 2, 'personne ne retire celles d''un autre');
update public.trip_wishes set until = th.day(-1); set role authenticated; select th.check_true((select count(*) = 0 from public.wish_mine()), 'recherche terminée : cachée'); reset role; select th.dep(8, 'Abidjan', 'Bouaké', now() + interval '1 day'); update public.trip_wishes set told_at = null; select th.check_true(th.sweep() = 0, 'et plus d''alerte');
update public.trip_wishes set created_at = now() - interval '91 days'; select th.sweep(); select th.check_true(th.n('public.trip_wishes') = 0, 'effacée après 90 jours');
select th.check_true((public.sys_tick() ->> 'wish_sweep') = '0', 'fait partie des tâches automatiques');
select th.check_true((select count(*) = 23 from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 'visiteurs : aucune fonction de plus');
do $$ begin raise notice '=== LOT 48 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
