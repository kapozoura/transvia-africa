-- Tests réels du Lot 22 (sièges gardés, notes, rappels, photos de location, plusieurs colis, tâches automatiques).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000206' || n::text $$;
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
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'com' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225070777777' || n) from (values (1,'Awa Voyageuse'),(2,'Ben Voisin'),(3,'Curieux Dehors'),(4,'Coursier Un'),(5,'Loueur Lo'),(6,'Patron Cie'),(7,'Autre Patron'),(9,'Modo')) x(n, nm);
insert into public.profile_roles (profile_id, role, status) values (th.u(5)::uuid, 'loueur', 'actif'), (th.u(6)::uuid, 'compagnie', 'actif'), (th.u(7)::uuid, 'compagnie', 'actif'), (th.u(4)::uuid, 'coursier', 'actif');
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
select public.wallet_post(th.u(n)::uuid, 300000, 'recharge_simulee', 'essai', null) from unnest(array[1, 2, 5]) n; update public.profiles set id_verified = true where id in (th.u(1)::uuid, th.u(2)::uuid);
insert into public.bus_companies (id, owner_id, name) values (th.u(6)::uuid, th.u(6)::uuid, 'Cie Lot22'), (th.u(7)::uuid, th.u(7)::uuid, 'Cie Autre'); insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.u(1)::uuid, th.u(6)::uuid, 'COM1', 'Grand', 50, true), (th.u(2)::uuid, th.u(6)::uuid, 'COM2', 'Grand', 50, true);
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) select th.u(n)::uuid, th.u(6)::uuid, th.u(least(n, 2))::uuid, 'Abidjan', 'Bouaké', now() + make_interval(days => d), now() + make_interval(days => d, hours => 5), 6000 from (values (1, 2), (2, 4), (3, 6)) x(n, d);
create function th.at(n int, i interval) returns void language sql security definer as $$ update public.bus_departures set departs_at = now() + i, arrives_at = now() + i + interval '5 hours' where id = th.u(n)::uuid $$;
create function th.age(p uuid, i interval) returns void language sql security definer as $$ update public.bus_bookings set created_at = now() - i where id = p $$;
create function th.expire() returns void language sql security definer as $$ update public.bus_holds set expires_at = now() - interval '1 second' $$;
create function th.ncount(n int, p text) returns bigint language sql security definer as $$ select count(*) from public.notifications where profile_id = th.u(n)::uuid and topic like p || '%' $$;
create function th.seat(n int) returns text language sql as $$ select '[{"seat":' || n || ',"name":"Test"}]' $$;
create function th.up(p_ref uuid, k int) returns text language plpgsql as $$ declare v text := p_ref || '/00000000-0000-0000-0000-0000000000' || lpad(k::text, 2, '0') || '.jpg'; begin insert into storage.objects (bucket_id, name) values ('location', v); return v; end $$;
grant execute on all functions in schema th to anon, authenticated;

-- ===== Sièges gardés =====
set role authenticated; select th.as_user(th.u(1));
select th.check_true(public.bus_hold(th.u(1)::uuid, '{5,6}') between now() + interval '9 minutes' and now() + interval '11 minutes', 'deux sièges gardés 10 minutes');
select th.check_true((select seats = '{5,6}' from public.bus_my_hold(th.u(1)::uuid)) and public.bus_taken_seats(th.u(1)::uuid) = '{}', 'mes sièges restent choisissables pour moi');
select th.expect_error($q$select public.bus_hold(th.u(1)::uuid, '{1,2,3,4,5}')$q$, '1 à 4', 'cinq sièges refusés'); select th.expect_error($q$select public.bus_hold(th.u(1)::uuid, '{51}')$q$, 'invalide', 'siège hors du car');
select th.as_user(th.u(2)); select th.check_true(public.bus_taken_seats(th.u(1)::uuid) = '{5,6}', 'le voisin les voit pris'); select th.expect_error($q$select public.bus_hold(th.u(1)::uuid, '{6}')$q$, 'vient d''être pris', 'le voisin ne peut pas les garder');
select th.expect_error($q$select public.bus_book(th.u(1)::uuid, th.seat(6)::jsonb, 0)$q$, 'en cours de réservation', 'le voisin ne peut pas les acheter'); select th.check_true(th.bal(2) = 300000, 'achat refusé : rien débité');
select public.bus_book(th.u(1)::uuid, th.seat(10)::jsonb, 0); select th.keep('b2', (select id from public.bus_my_bookings() limit 1)); select th.expect_error($q$select public.bus_change(th.id('b2'), th.u(1)::uuid, '{6}', 0)$q$, 'en cours de réservation', 'ni par une modification de billet');
select th.as_user(th.u(1)); select public.bus_hold(th.u(1)::uuid, '{5}'); select th.as_user(th.u(2)); select th.check_true(public.bus_taken_seats(th.u(1)::uuid) = '{5,10}', 'siège abandonné : libéré tout de suite');
select th.as_user(th.u(1)); select th.keep('b1', public.bus_book(th.u(1)::uuid, th.seat(5)::jsonb, 0)); select th.check_true((select count(*) = 0 from public.bus_my_hold(th.u(1)::uuid)), 'achat fait : réservation provisoire effacée');
select public.bus_hold(th.u(1)::uuid, '{7}'); select th.expire(); select th.as_user(th.u(2)); select th.check_true(7 <> all (public.bus_taken_seats(th.u(1)::uuid)), 'délai passé : siège de nouveau libre'); select public.bus_hold(th.u(1)::uuid, '{7}'); select public.bus_hold(th.u(2)::uuid, '{8}'); select th.check_true((select count(*) = 0 from public.bus_my_hold(th.u(1)::uuid)), 'un seul car à la fois'); select public.bus_release_hold(); select th.check_true((select count(*) = 0 from public.bus_my_hold(th.u(2)::uuid)), 'libération à la demande');
select th.expect_error('select * from public.bus_holds', 'permission denied', 'table des sièges gardés fermée');

-- ===== Rappels =====
reset role; select th.age(th.id('b1'), '3 days'); select th.age(th.id('b2'), '3 days');
select public.bus_remind(); select th.check_true(th.ncount(1, 'rappel-autocar') = 0, 'à 48 h : pas de rappel');
select th.at(1, '23 hours'); select th.check_true(public.bus_remind() >= 2, 'à moins de 24 h : rappel aux deux voyageurs'); select th.expect(1, 'rappel-autocar:', 'Votre autocar part dans 24 heures | Abidjan → Bouaké%/autocar/billets/%', 'texte du rappel 24 h');
select public.bus_remind(); select th.check_true(th.ncount(1, 'rappel-autocar') = 1, 'jamais deux fois le même');
select th.at(1, '110 minutes'); select public.bus_remind(); select th.expect(1, 'rappel-autocar:', '%2 heures%préparez votre QR code%', 'rappel 2 h'); select th.at(1, '25 minutes'); select public.bus_remind(); select th.expect(1, 'rappel-autocar:', '%30 minutes%', 'rappel 30 min');
select th.at(2, '20 minutes'); set role authenticated; select th.as_user(th.u(2)); select th.keep('b3', public.bus_book(th.u(2)::uuid, th.seat(1)::jsonb, 0)); reset role; select public.bus_remind(); select th.check_true(not exists (select 1 from public.notifications where topic = 'rappel-autocar:' || th.id('b3')), 'billet acheté 20 min avant : pas de rappel inutile');
select th.at(2, '4 days');

-- ===== Notes =====
set role authenticated; select th.as_user(th.u(1)); select th.expect_error($q$select public.bus_rate(th.id('b1'), 5, '')$q$, 'après l''arrivée', 'pas de note avant l''arrivée');
reset role; update public.bus_bookings set status = 'arrive' where id in (th.id('b1'), th.id('b2')); select th.at(1, '-6 hours');
set role authenticated; select th.as_user(th.u(3)); select th.expect_error($q$select public.bus_rate(th.id('b1'), 5, '')$q$, 'introuvable', 'on ne note pas le voyage d''un autre');
select th.as_user(th.u(1)); select th.expect_error($q$select public.bus_rate(th.id('b1'), 6, '')$q$, '1 à 5', 'six étoiles refusées'); select th.expect_error($q$select public.bus_rate(th.id('b1'), 5, 'Appelez le 07 08 09 10 11')$q$, 'Pas de numéro', 'pas de numéro dans un commentaire');
select public.bus_rate(th.id('b1'), 4, 'Car propre, parti à l''heure'); select th.expect(6, 'note-autocar:', 'Nouvelle note : 4 sur 5%', 'compagnie prévenue'); select th.expect_error($q$select public.bus_rate(th.id('b1'), 1, '')$q$, 'déjà noté', 'une note par billet');
select th.as_user(th.u(2)); select public.bus_rate(th.id('b2'), 1, 'Très en retard'); select th.check_true((select average = 2.5 and ratings = 2 and jsonb_array_length(comments) = 2 and comments::text not like '%Awa%' and comments->0->>'id' is null from public.bus_ratings_public(th.u(2)::uuid)), 'moyenne et commentaires sans nom');
select th.as_user(th.u(7)); select th.expect_error($q$select public.bus_rating_reply(th.id('b1'), 'Merci')$q$, 'introuvable', 'une autre compagnie ne répond pas'); select th.check_true((select count(*) = 0 from public.bus_company_ratings()), 'ni ne lit la liste');
select th.as_user(th.u(6)); select public.bus_rating_reply(th.id('b2'), 'Désolés, panne sur la route'); select th.expect(2, 'reponse-autocar:', 'La compagnie a répondu%', 'voyageur prévenu de la réponse'); select th.expect_error($q$select public.bus_rating_reply(th.id('b2'), 'Encore')$q$, 'déjà répondue', 'une seule réponse'); select th.expect_error($q$select public.bus_rating_hide(th.id('b2'), true)$q$, 'équipe Transvia', 'la compagnie ne masque rien'); select th.check_true((select count(*) = 2 and min(average) = 2.5 from public.bus_company_ratings()), 'liste de la compagnie');
select th.as_user(th.u(9)); select public.bus_rating_hide(th.id('b2'), true); select th.check_true((select average = 2.5 and jsonb_array_length(comments) = 1 from public.bus_ratings_public(th.u(2)::uuid)), 'commentaire masqué par l''équipe : les étoiles comptent toujours');

-- ===== Photos de location =====
reset role; insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status) values (th.u(1)::uuid, th.u(5)::uuid, 'voiture', 'COM LOC', 'Kia', 'Abidjan', 'Cocody', 20000, 50000, 'en_validation');
set role authenticated; select th.as_user(th.u(3)); select th.expect_error($q$select th.up(th.u(1)::uuid, 1)$q$, 'row-level security', 'un inconnu n''envoie pas de photo');
select th.as_user(th.u(5)); select public.rental_photo_add(th.u(1)::uuid, th.up(th.u(1)::uuid, k)) from generate_series(1, 6) k; select th.check_true((select count(*) = 6 and bool_and(place = 'annonce') from public.rental_photo_list(array[th.u(1)::uuid])), 'six photos d''annonce');
select th.expect_error($q$select public.rental_photo_add(th.u(1)::uuid, th.up(th.u(1)::uuid, 7))$q$, 'Six photos', 'pas une de plus'); select th.expect_error($q$select public.rental_photo_add(th.u(1)::uuid, th.u(1) || '/absent.jpg')$q$, 'introuvable', 'photo jamais envoyée');
select th.as_user(th.u(1)); select th.check_true((select count(*) = 0 from public.rental_photo_list(array[th.u(1)::uuid])) and (select count(*) = 0 from storage.objects where bucket_id = 'location'), 'annonce pas encore validée : photos invisibles'); select th.as_user(th.u(9)); select th.check_true((select count(*) = 6 from public.rental_photo_list(array[th.u(1)::uuid])), 'l''équipe les voit pour valider');
reset role; set session_replication_role = replica; update public.rental_vehicles set status = 'publiee' where id = th.u(1)::uuid; reset session_replication_role; set role authenticated; select th.as_user(th.u(1)); select th.check_true((select count(*) = 6 from public.rental_photo_list(array[th.u(1)::uuid])) and (select count(*) = 6 from storage.objects where bucket_id = 'location'), 'annonce publiée : photos visibles');
select th.expect_error($q$select public.rental_photo_remove((select id from public.rental_photo_list(array[th.u(1)::uuid]) limit 1))$q$, 'introuvable', 'un client ne retire rien'); select th.as_user(th.u(5)); select public.rental_photo_remove((select id from public.rental_photo_list(array[th.u(1)::uuid]) limit 1)); select th.check_true((select count(*) = 5 from public.rental_photo_list(array[th.u(1)::uuid])), 'le propriétaire retire une photo');
select th.as_user(th.u(1)); select th.keep('l1', public.rental_request(th.u(1)::uuid, current_date, current_date + 1, false, 'PC-12345', true, 90000)); select th.expect_error($q$select th.up(th.id('l1'), 1)$q$, 'row-level security', 'demande pas encore acceptée : pas d''état des lieux');
select th.as_user(th.u(5)); select public.rental_accept(th.id('l1')); select public.rental_photo_add(th.id('l1'), th.up(th.id('l1'), 1)); select th.keep('code', null); select th.as_user(th.u(1)); select set_config('th.code', public.rental_my_code(th.id('l1')), false); select public.rental_photo_add(th.id('l1'), th.up(th.id('l1'), 2));
select th.check_true((select count(*) = 2 and bool_and(place = 'depart') and count(*) filter (where by_owner) = 1 from public.rental_photo_list(array[th.id('l1')])), 'état des lieux de départ : une photo de chacun');
select th.as_user(th.u(2)); select th.check_true((select count(*) = 0 from public.rental_photo_list(array[th.id('l1')])), 'un autre client ne voit pas l''état des lieux');
select th.as_user(th.u(5)); select public.rental_handover(th.id('l1'), current_setting('th.code'), 1000, 'ok'); select public.rental_photo_add(th.id('l1'), th.up(th.id('l1'), 3)); select public.rental_photo_add(th.id('l1'), th.up(th.id('l1'), 4), 'depart'); select th.expect_error($q$select public.rental_photo_remove((select id from public.rental_photo_list(array[th.id('l1')]) limit 1))$q$, 'introuvable', 'une photo d''état des lieux ne s''efface pas');
select th.check_true((select array_agg(place order by place) = '{depart,depart,depart,retour}' from public.rental_photo_list(array[th.id('l1')])), 'départ et retour séparés'); select public.rental_confirm_return(th.id('l1'), 1100, 'ok'); select th.expect_error($q$select th.up(th.id('l1'), 5)$q$, 'row-level security', 'location terminée : plus d''ajout'); select th.check_true((select count(*) = 4 from public.rental_photo_list(array[th.id('l1')])), 'mais les photos restent lisibles');

-- ===== Plusieurs colis =====
reset role; update public.profiles set staff_role = 'fondateur' where id = th.u(9)::uuid; set role authenticated; select th.as_user(th.u(9)); select set_config('th.gap', (select gap_fcfa::text from public.fin_overview()), false);
select th.as_user(th.u(1)); select set_config('th.b', th.bal(1)::text, false);
create or replace function pg_temp.items(n int) returns jsonb language sql as $$ select jsonb_agg(jsonb_build_object('weight', 2, 'size', 'petit', 'declared', 5000)) from generate_series(1, n) $$;
select set_config('th.q', (select total::text from public.colis_quote_many(th.u(2)::uuid, pg_temp.items(3), 'standard', 'standard')), false); select th.check_true(current_setting('th.q')::int = 3 * (select total from public.colis_quote(th.u(2)::uuid, 2, 'petit', 'standard', 'standard')), 'prix de l''envoi = somme des colis');
select th.expect_error($q$select public.colis_send_many(th.u(2)::uuid, 'Koffi', '0708091011', pg_temp.items(6), 'standard', 'standard', true)$q$, '1 à 5', 'six colis refusés');
select th.expect_error($q$select public.colis_send_many(th.u(2)::uuid, 'Koffi', '0708091011', pg_temp.items(1) || '[{"weight":45,"size":"petit","declared":5000}]', 'standard', 'standard', true)$q$, 'Colis 2 :', 'le deuxième trop lourd : dit lequel'); select th.check_true(th.bal(1) = current_setting('th.b')::bigint and (select count(*) = 0 from public.colis_parcels where sender_id = th.u(1)::uuid), 'envoi refusé : rien créé, rien débité');
select th.keep('c1', public.colis_send_many(th.u(2)::uuid, 'Koffi', '0708091011', pg_temp.items(3), 'standard', 'standard', true)); select th.check_true(th.bal(1) = current_setting('th.b')::bigint - current_setting('th.q')::int, 'trois colis payés en une fois');
reset role; select th.check_true((select count(*) = 3 and count(distinct ref) = 3 and count(distinct otp) = 1 and count(distinct group_id) = 1 from public.colis_parcels where sender_id = th.u(1)::uuid), 'trois références, un seul code de retrait'); set role authenticated;
select public.colis_cancel(th.id('c1')); select th.check_true(th.bal(1) = current_setting('th.b')::bigint - current_setting('th.q')::int * 2 / 3, 'on annule un colis sans toucher aux autres');
select public.colis_send_many(th.u(2)::uuid, 'Koffi', '0708091011', pg_temp.items(1), 'standard', 'standard', true); reset role; select th.check_true((select count(*) = 1 from public.colis_parcels where sender_id = th.u(1)::uuid and group_id is null), 'un seul colis : pas de groupe');
insert into public.colis_couriers (profile_id, city, zone, vehicle, plate, online) values (th.u(4)::uuid, 'Abidjan', 'Cocody', 'moto', 'AB123CI', true);
set role authenticated; select th.as_user(th.u(2)); select th.keep('c2', public.colis_send_many(th.u(2)::uuid, 'Koffi', '0708091011', pg_temp.items(2), 'standard', 'standard', true, jsonb_build_object('mode', 'domicile', 'zone', 'Cocody', 'address', 'Rue des Jardins 12', 'date', (current_date + 1)::text, 'hour', '10')));
reset role; select th.keep('leg', (select id from public.colis_legs where parcel_id = th.id('c2'))); set role authenticated; select th.as_user(th.u(4)); select th.check_true(public.colis_take_all(th.id('leg')) = 2, 'le coursier prend tout l''envoi d''un coup'); select th.check_true(public.colis_my_otp(th.id('c2')) is null, 'le coursier ne lit pas le code');

-- ===== Tâches automatiques =====
select th.expect_error('select public.sys_tick()', 'permission denied', 'personne ne lance la tâche à la main'); select th.expect_error('select public.bus_remind()', 'permission denied', 'ni les rappels');
select th.as_user(th.u(2)); select set_config('th.b', th.bal(2)::text, false); select public.vtc_book('Plateau', 'Cocody', 'eco'); reset role; update public.vtc_rides set created_at = now() - interval '11 minutes' where passenger_id = th.u(2)::uuid;
select set_config('request.jwt.claim.sub', '', false); select set_config('request.jwt.claim.role', '', false); select th.expect_error('select public.vtc_sweep()', 'Connexion', 'sans tâche ni compte : toujours refusé');
select set_config('th.t', public.sys_tick()::text, false); select th.check_true(current_setting('th.t') not like '%ERREUR%' and current_setting('th.t')::jsonb ?& array['bus_remind', 'vtc_sweep', 'carpool_release', 'fret_sweep', 'rental_sweep', 'tp_sweep'], 'les six tâches passent : ' || current_setting('th.t'));
select th.check_true(th.bal(2) = current_setting('th.b')::bigint, 'course sans chauffeur : remboursée sans que personne n''ouvre la page'); select th.expect_error('select public.vtc_sweep()', 'Connexion', 'l''autorisation s''arrête avec la tâche');
select th.check_true((select string_agg(distinct p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'execute') and p.prorettype <> 'trigger'::regtype) = 'colis_track,fret_track,growth_visit,sec_shared,sup_create,tp_passages,tp_plan,tp_visible,vis_goods,vis_rentals,vis_trips,vis_vtc', 'aucune fonction de plus pour les visiteurs');
select th.check_true((select bool_and(relrowsecurity) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'), 'toutes les tables protégées');

-- ===== Compte entreprise et code promo =====
insert into public.fret_companies (id, owner_id, name) values (th.u(5)::uuid, th.u(5)::uuid, 'SARL Lot22');
insert into public.adv_codes (code, name, percent, max_fcfa, services, budget_fcfa, starts_on, ends_on, status, author_id) values ('LOT22', 'Essai', 10, 5000, '{colis}', 100000, current_date - 1, current_date + 5, 'active', th.u(9)::uuid);
create function th.args(n int) returns jsonb language sql as $$ select jsonb_build_object('p_departure', th.u(2), 'p_recipient_name', 'Koffi', 'p_recipient_phone', '0708091011', 'p_items', (select jsonb_agg(jsonb_build_object('weight', 2, 'size', 'petit', 'declared', 5000)) from generate_series(1, n)), 'p_service', 'standard', 'p_tier', 'standard', 'p_forbidden_ack', true, 'p_pickup', null, 'p_delivery', null) $$; grant execute on all functions in schema th to authenticated;
set role authenticated; select th.as_user(th.u(5)); select set_config('th.b', th.bal(5)::text, false);
select th.check_true((select j->>'status' = 'fait' and (j->>'amount')::int = current_setting('th.q')::int and j->>'label' like '%(3 colis)' from public.corp_order(th.u(5)::uuid, 'colis', th.args(3), 'Échantillons') j), 'entreprise : envoi de trois colis payé en une fois');
reset role; select th.check_true((select count(*) = 3 and sum(paid_fcfa) = current_setting('th.q')::int from public.corp_orders where company_id = th.u(5)::uuid), 'une ligne de dépense par colis');
set role authenticated; select th.as_user(th.u(1)); select th.expect_error($q$select public.adv_order('colis', th.args(2), 'LOT22')$q$, 'un seul colis à la fois', 'code promo : pas sur un envoi de plusieurs colis'); select th.check_true((select (j->>'discount')::int > 0 from public.adv_order('colis', th.args(1), 'LOT22') j), 'code promo : un seul colis, réduction appliquée');
reset role; update public.profiles set staff_role = 'fondateur' where id = th.u(9)::uuid; set role authenticated; select th.as_user(th.u(9)); select th.check_true((select gap_fcfa::text = current_setting('th.gap') and entries_gap_fcfa = 0 from public.fin_overview()), 'comptes : aucun écart créé par les envois, l''entreprise, le code promo et les tâches');
\echo '=== LOT 22 : TOUS LES CONTRÔLES PASSENT ==='
