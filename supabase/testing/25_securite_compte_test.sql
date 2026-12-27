-- Tests réels du Lot 24 (code PIN, appareils, VTC répété, quais, objets trouvés, entretien, idées).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000208' || n::text $$;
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
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'pin' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225070999999' || n) from (values (1,'Awa Voyageuse'),(2,'Ben Voisin'),(3,'Agent Gare'),(5,'Flotte Fret'),(6,'Patron Cie'),(7,'Autre Patron'),(9,'Modo')) x(n, nm);
insert into public.profile_roles (profile_id, role, status) values (th.u(5)::uuid, 'chauffeur_fret', 'actif'), (th.u(6)::uuid, 'compagnie', 'actif'), (th.u(7)::uuid, 'compagnie', 'actif');
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid; select public.wallet_post(th.u(n)::uuid, 100000, 'recharge_simulee', 'essai', null) from unnest(array[1, 2]) n;
insert into public.bus_companies (id, owner_id, name) values (th.u(6)::uuid, th.u(6)::uuid, 'Cie Lot24'), (th.u(7)::uuid, th.u(7)::uuid, 'Cie Autre24'); insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.u(1)::uuid, th.u(6)::uuid, 'PIN1', 'Grand', 50, true); insert into public.bus_staff (company_id, profile_id, role) values (th.u(6)::uuid, th.u(3)::uuid, 'gare');
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) values (th.u(1)::uuid, th.u(6)::uuid, th.u(1)::uuid, 'Abidjan', 'Bouaké', now() + interval '2 days', now() + interval '2 days 5 hours', 6000);
insert into auth.sessions (id, user_id, created_at) values ('aaaaaaaa-0000-0000-0000-000000000001', th.u(1)::uuid, now() - interval '3 days'), ('aaaaaaaa-0000-0000-0000-000000000002', th.u(1)::uuid, now() - interval '1 day'), ('aaaaaaaa-0000-0000-0000-000000000003', th.u(2)::uuid, now()), ('aaaaaaaa-0000-0000-0000-000000000004', th.u(1)::uuid, now());
create function th.sess(k int) returns void language sql as $$ select set_config('request.jwt.claims', case when k is null then '' else jsonb_build_object('session_id', 'aaaaaaaa-0000-0000-0000-00000000000' || k)::text end, false) $$;
create function th.seat(n int) returns jsonb language sql as $$ select jsonb_build_array(jsonb_build_object('seat', n, 'name', 'Test')) $$;
create function th.n(q text) returns bigint language plpgsql security definer as $$ declare v bigint; begin execute q into v; return v; end $$;
grant execute on all functions in schema th to anon, authenticated;

-- ===== Code PIN =====
set role authenticated; select th.as_user(th.u(1)); select th.sess(1);
select th.check_true((select not active and not unlocked from public.sec_pin_state()), 'pas de code au départ'); select public.bus_book(th.u(1)::uuid, th.seat(1), 0); select th.check_true(th.bal(1) = 93500, 'sans code PIN : achat comme avant');
select th.check_true(public.sec_pin_set('123')->>'message' like '%4 à 6%' and public.sec_pin_set('1234')->>'message' like '%facile%' and public.sec_pin_set('7777')->>'message' like '%facile%' and public.sec_pin_set('98765')->>'message' like '%facile%', 'codes trop courts ou trop faciles refusés');
select th.check_true((public.sec_pin_set('4071')->>'ok')::boolean, 'code enregistré'); select th.expect_error('select * from public.sec_pins', 'permission denied', 'code illisible, même par son propriétaire'); select th.check_true(th.n($q$select count(*) from public.sec_pins where hash like '%4071%'$q$) = 0, 'jamais gardé en clair');
select th.expect_error($q$select public.bus_book(th.u(1)::uuid, th.seat(2), 0)$q$, 'Code PIN demandé', 'achat sans code : refusé'); select th.expect_error($q$select public.vtc_book('Plateau', 'Cocody', 'eco')$q$, 'Code PIN demandé', 'pareil pour un VTC'); select th.check_true(th.bal(1) = 93500, 'rien débité');
select th.check_true(public.sec_pin_check('0000')->>'message' like '%reste 4%', 'code faux : essais comptés'); select th.check_true((public.sec_pin_check('4071')->>'ok')::boolean, 'bon code'); select public.bus_book(th.u(1)::uuid, th.seat(2), 0); select th.check_true(th.bal(1) = 87500, 'achat accepté après le code');
select th.sess(2); select th.expect_error($q$select public.bus_book(th.u(1)::uuid, th.seat(3), 0)$q$, 'Code PIN demandé', 'le code saisi sur un appareil ne vaut pas sur un autre');
select th.sess(1); reset role; update public.sec_pin_unlocks set until = now() - interval '1 second'; set role authenticated; select th.expect_error($q$select public.bus_book(th.u(1)::uuid, th.seat(3), 0)$q$, 'Code PIN demandé', 'après 2 minutes : redemandé');
select public.sec_pin_check('1111') from generate_series(1, 4); select th.check_true(public.sec_pin_check('1111')->>'message' like 'Trop de codes faux%', 'cinquième code faux : bloqué'); select th.check_true(public.sec_pin_check('4071')->>'message' like 'Trop de codes faux%', 'même le bon code attend'); select th.expect(1, 'pin', 'Code PIN bloqué%', 'personne prévenue');
select th.check_true((select locked_until is not null from public.sec_pin_state()), 'blocage visible'); reset role; update public.sec_pins set locked_until = null; set role authenticated;
select th.check_true(public.sec_pin_set('5082', '9999')->>'message' like 'Code PIN faux%', 'changer demande l''ancien code'); select th.check_true((public.sec_pin_set('5082', '4071')->>'ok')::boolean and not (public.sec_pin_check('4071')->>'ok')::boolean, 'code changé'); select th.check_true(not (public.sec_pin_remove('0001')->>'ok')::boolean, 'retirer aussi');
select th.sess(4); select th.check_true((select fresh from public.sec_pin_state()) and (public.sec_pin_set('6093')->>'ok')::boolean, 'code oublié : nouvelle connexion, nouveau code'); select th.check_true((public.sec_pin_remove(null)->>'ok')::boolean, 'ou retrait');
select th.as_user(th.u(2)); select th.sess(4); select th.check_true((select not fresh from public.sec_pin_state()), 'la connexion d''un autre ne compte pas');

-- ===== Appareils =====
select th.as_user(th.u(1)); select th.sess(1); select public.sec_login_note('Chrome sur Android', 'Abidjan'); select th.check_true(th.last(1, 'connexion:') is null, 'premier appareil : pas d''alerte'); select th.sess(4); select public.sec_login_note('Firefox sur Windows', 'Paris'); select th.expect(1, 'connexion:', 'Nouvelle connexion%Firefox sur Windows, Paris%', 'nouvel appareil : alerte');
select th.check_true((select count(*) = 3 and count(*) filter (where here) = 1 and count(*) filter (where agent = 'Appareil inconnu') = 1 from public.sec_devices()), 'trois appareils, le mien repéré'); select th.sess(3); select public.sec_login_note('Pirate', null); select th.check_true(th.n($q$select count(*) from public.sec_logins where agent = 'Pirate'$q$) = 0, 'une connexion qui n''est pas à moi n''est pas notée');
select th.sess(4); select th.expect_error($q$select public.sec_device_close('aaaaaaaa-0000-0000-0000-000000000003')$q$, 'introuvable', 'pas l''appareil d''un autre'); select th.expect_error($q$select public.sec_device_close('aaaaaaaa-0000-0000-0000-000000000004')$q$, 'introuvable', 'pas l''appareil en cours'); select th.check_true(public.sec_device_close('aaaaaaaa-0000-0000-0000-000000000001') = 1, 'un appareil déconnecté'); select th.check_true((select count(*) = 1 from public.sec_devices() where not open and agent = 'Chrome sur Android'), 'reste dans l''historique'); select th.check_true(public.sec_device_close() = 1 and th.n('select count(*) from auth.sessions') = 2, 'puis tous les autres');

-- ===== VTC répété =====
select set_config('th.b', th.bal(1)::text, false); select th.sess(null);
select th.expect_error($q$select public.vtc_series_create('Plateau', 'Cocody', 'eco', '{}', '{}', '08:00', current_date + 1, current_date + 20)$q$, 'au moins un jour', 'sans jour : refusé'); select th.expect_error($q$select public.vtc_series_create('Plateau', 'Cocody', 'eco', '{}', '{1}', '08:00', current_date + 1, current_date + 200)$q$, 'trois mois', 'trop long'); select th.expect_error($q$select public.vtc_series_create('Plateau', 'Lune', 'eco', '{}', '{1}', '08:00', current_date + 1, current_date + 20)$q$, 'Zone', 'quartier inconnu');
create temp table s as select public.vtc_series_create('Plateau', 'Cocody', 'eco', '{}', '{1,2,3,4,5,6,7}', ((now() + interval '3 hours') at time zone 'Africa/Abidjan')::time, (now() at time zone 'Africa/Abidjan')::date, current_date + 20) j; grant all on s to authenticated;
select th.check_true((select (j->>'booked')::int = 2 from s) and th.bal(1) = current_setting('th.b')::int - 3800, 'courses des 48 prochaines heures réservées et payées, pas les autres'); select th.check_true((select booked = 2 and active and price_fcfa = 1900 and problem is null from public.vtc_series_list()), 'liste');
reset role; select th.as_user(null); select set_config('request.jwt.claim.sub', '', false); select public.sys_tick(); select th.check_true((select count(*) = 2 from public.vtc_rides where passenger_id = th.u(1)::uuid), 'la tâche ne réserve jamais deux fois'); select th.expect_error('select public.vtc_series_run()', 'tâche automatique', 'hors de la tâche : refusé');
insert into public.sec_pins (profile_id, hash) values (th.u(1)::uuid, 'x'); delete from public.vtc_series_rides where day = (select max(day) from public.vtc_series_rides); select set_config('th.t', public.sys_tick()::text, false); select th.check_true((current_setting('th.t')::jsonb->>'vtc_series_run')::int = 1 and current_setting('th.t') not like '%ERREUR%', 'la tâche réserve au nom de la personne, sans code PIN'); select th.expect(1, 'serie-vtc:', 'Course répétée réservée%', 'et la prévient'); select th.check_true(coalesce(current_setting('request.jwt.claim.sub', true), '') = '', 'la tâche ne garde pas l''identité'); delete from public.sec_pins;
update public.wallets set balance_fcfa = 100 where profile_id = th.u(1)::uuid; delete from public.vtc_series_rides where day = (select max(day) from public.vtc_series_rides); select public.sys_tick(); select th.expect(1, 'serie-vtc:', 'Course du %Solde Wallet insuffisant%', 'solde trop bas : personne prévenue'); select th.check_true((select count(*) = 1 from public.vtc_series_rides where problem like 'Solde%'), 'et nouvel essai prévu'); update public.wallets set balance_fcfa = 50000 where profile_id = th.u(1)::uuid; select public.sys_tick(); select th.check_true((select count(*) = 0 from public.vtc_series_rides where ride_id is null), 'réservée dès que le solde suffit');
set role authenticated; select th.as_user(th.u(2)); select th.expect_error($q$select public.vtc_series_stop((select (j->>'id')::uuid from s), true)$q$, 'introuvable', 'on n''arrête pas la série d''un autre'); select th.as_user(th.u(1)); select th.check_true(public.vtc_series_stop((select (j->>'id')::uuid from s), true) = 2, 'arrêt avec annulation des courses à venir'); reset role; select set_config('request.jwt.claim.sub', '', false); select set_config('th.t', public.sys_tick()::text, false); select th.check_true((current_setting('th.t')::jsonb->>'vtc_series_run')::int = 0, 'série arrêtée : plus de réservation');

-- ===== Quais et objets =====
set role authenticated; select th.as_user(th.u(7)); select th.expect_error($q$select public.bus_set_quay(th.u(1)::uuid, '4')$q$, 'Réservé', 'une autre compagnie ne change pas le quai'); select th.as_user(th.u(3)); select th.check_true(public.bus_set_quay(th.u(1)::uuid, '4') = 2, 'l''agent de gare indique le quai'); select th.expect(1, 'quai:', 'Votre autocar part du quai 4%', 'voyageur prévenu'); select th.check_true(public.bus_set_quay(th.u(1)::uuid, '4') = 0, 'même quai : pas de deuxième message'); select public.bus_set_quay(th.u(1)::uuid, 'B2'); select th.expect(1, 'quai:', 'Changement de quai : B2%', 'changement annoncé');
reset role; select th.keep('b', (select id from public.bus_bookings where passenger_id = th.u(1)::uuid limit 1)); set role authenticated; select th.as_user(th.u(1)); select th.expect_error($q$select public.bus_lost_declare(th.id('b'), 'Un sac noir')$q$, 'pas encore fait', 'pas avant le voyage'); reset role; update public.bus_bookings set status = 'arrive' where id = th.id('b'); set role authenticated;
select public.bus_lost_declare(th.id('b'), 'Un sac noir avec un ordinateur'); select th.expect(3, 'objet-car:', 'Objet perdu déclaré%', 'agent prévenu'); select th.expect(6, 'objet-car:', 'Objet perdu déclaré%', 'patron prévenu'); select th.as_user(th.u(2)); select th.expect_error($q$select public.bus_lost_declare(th.id('b'), 'Un sac noir')$q$, 'introuvable', 'pas sur le voyage d''un autre');
select th.as_user(th.u(7)); select th.check_true((select count(*) = 0 from public.bus_lost_company()), 'autre compagnie : rien'); select th.as_user(th.u(3)); select th.check_true((select phone is not null and seats is not null from public.bus_lost_company()), 'téléphone et siège visibles pour l''agent'); select th.expect_error($q$select public.bus_lost_answer((select id from public.bus_lost_company()), true, '')$q$, 'où et quand', 'dire où le récupérer'); select public.bus_lost_answer((select id from public.bus_lost_company()), true, 'Gare d''Adjamé, 8 h à 18 h', 'Casier 3'); select th.expect(1, 'objet-car:', 'Votre objet est retrouvé%Adjamé%', 'voyageur prévenu');
select public.bus_lost_found('Parapluie rouge', 'Casier 1'); select public.bus_lost_returned((select id from public.bus_lost_company() where passenger is not null), 'Awa'); select th.check_true((select count(*) filter (where status = 'rendu' and phone is null) = 1 and count(*) filter (where status = 'retrouve') = 1 from public.bus_lost_company()), 'objet rendu : téléphone caché, l''autre objet en attente'); select th.as_user(th.u(1)); select th.check_true((select status = 'rendu' from public.bus_lost_mine(th.id('b'))), 'suivi côté voyageur');

-- ===== Entretien des camions =====
reset role; insert into public.fret_trucks (id, owner_id, plate, model, truck_type, volume_m3, payload_kg, approved) values (th.u(1)::uuid, th.u(5)::uuid, 'PINFRET', 'Actros', 'semi', 80, 25000, true);
set role authenticated; select th.as_user(th.u(1)); select th.expect_error($q$select public.fret_maint_add(th.u(1)::uuid, 'vidange', current_date + 5, 0, '')$q$, 'introuvable', 'pas le camion d''un autre'); select th.as_user(th.u(5)); select public.fret_maint_add(th.u(1)::uuid, 'vidange', current_date + 5, 60000, 'Garage Koné'); select public.fret_maint_add(th.u(1)::uuid, 'pneus', current_date + 60, 0, '');
reset role; select set_config('request.jwt.claim.sub', '', false); select public.sys_tick(); select th.expect(5, 'entretien:', 'Entretien à faire : PINFRET%', 'rappel une semaine avant'); select public.sys_tick(); select th.check_true((select count(*) = 1 from public.notifications where profile_id = th.u(5)::uuid and topic like 'entretien:%'), 'un seul rappel, pas pour dans deux mois');
set role authenticated; select th.as_user(th.u(5)); select public.fret_maint_done((select id from public.fret_maint_list() where kind = 'vidange'), current_date, 65000); select th.check_true((select cost_fcfa = 65000 and done_on = current_date from public.fret_maint_list() where kind = 'vidange'), 'entretien fait'); select public.fret_maint_delete((select id from public.fret_maint_list() where kind = 'pneus')); select th.check_true((select count(*) = 1 from public.fret_maint_list()), 'entretien supprimé');

-- ===== Idées =====
select th.as_user(th.u(1)); select public.idea_send('vtc', 'Ajouter un siège bébé dans les VTC'); select th.expect(9, 'idee:', 'Nouvelle idée%', 'équipe prévenue'); select th.expect_error($q$select public.idea_send('vtc', 'court')$q$, '10 à 600', 'trop court'); select th.as_user(th.u(2)); select th.check_true((select count(*) = 0 from public.idea_list()), 'invisible avant l''accord de l''équipe'); select th.check_true((select count(*) = 0 from public.idea_team_list()), 'liste de l''équipe fermée'); select th.expect_error($q$select public.idea_decide(th.u(1)::uuid, 'faite', '', true)$q$, 'équipe Transvia', 'un client ne décide pas');
select th.as_user(th.u(9)); select th.expect_error($q$select public.idea_decide((select id from public.idea_team_list() limit 1), 'refusee', '', true)$q$, 'pourquoi', 'refus à expliquer'); select public.idea_decide((select id from public.idea_team_list() limit 1), 'prevue', 'Bonne idée', true); select th.expect(1, 'idee:', 'Votre idée est prévue | Bonne idée%', 'auteur prévenu');
select th.as_user(th.u(2)); select th.check_true((select t::text not like '%Awa%' and not mine from public.idea_list() t), 'visible sans nom'); select public.idea_vote((select id from public.idea_list())); select th.check_true((select votes = 1 and voted from public.idea_list()), 'vote'); select public.idea_vote((select id from public.idea_list())); select th.check_true((select votes = 0 from public.idea_list()), 'vote retiré'); select th.as_user(th.u(1)); select th.expect_error($q$select public.idea_vote((select id from public.idea_list()))$q$, 'introuvable', 'pas pour sa propre idée'); select public.idea_send('autre', 'Une autre idée ' || n) from generate_series(1, 4) n; select th.expect_error($q$select public.idea_send('autre', 'Une idée de trop')$q$, 'Cinq idées', 'cinq par jour');
reset role; select th.check_true((select string_agg(distinct p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'execute') and p.prorettype <> 'trigger'::regtype) = 'colis_track,fret_track,growth_visit,sec_shared,sup_create,tp_passages,tp_plan,tp_visible,vis_goods,vis_rentals,vis_trips,vis_vtc', 'aucune fonction de plus pour les visiteurs'); select th.check_true((select bool_and(relrowsecurity) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'), 'toutes les tables protégées');
\echo '=== LOT 24 : TOUS LES CONTRÔLES PASSENT ==='
