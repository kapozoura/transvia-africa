-- Tests réels du Lot 13 (Sécurité).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000131' || n::text $$;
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

insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'secu' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507111111' || n)
from (values (1,'Awa Passagère'),(2,'Koffi Conducteur'),(3,'Yao Passager'),(4,'Tiers Curieux'),(8,'Finance S'),(9,'Admin Treize')) x(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid; update public.profiles set staff_role = 'finance' where id = th.u(8)::uuid;
insert into public.profile_roles (profile_id, role, status) select th.u(2)::uuid, r::transvia_role, 'actif' from unnest(array['chauffeur_vtc','conducteur_covoiturage']) r;
select public.wallet_post(th.u(n)::uuid, 100000, 'recharge_simulee', 'essai', null) from unnest(array[1,3]) n;
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa) values (th.u(5)::uuid, th.u(2)::uuid, 'Abidjan', 'Bouaké', now() + interval '3 hours', 3, 5000);
insert into public.vtc_vehicles (owner_id, plate, model, category, approved) values (th.u(2)::uuid, 'SEC1', 'Yaris', 'xl', true);
insert into public.vtc_drivers (profile_id, vehicle_id, online, zone) select owner_id, id, true, 'Plateau' from public.vtc_vehicles where plate = 'SEC1';

-- ===== Contacts =====
set role authenticated; select th.as_user(th.u(1));
select public.sec_contact_add('Maman', '07 01 02 03 04');
select th.check_true((select phone from public.sec_contacts) = '0701020304', 'contact ajouté, numéro nettoyé');
select th.expect_error($q$select public.sec_contact_add('Maman', '0701020304')$q$, 'déjà', 'contact en double refusé');
select th.expect_error($q$select public.sec_contact_add('X y', 'javascript:1')$q$, 'invalide', 'numéro invalide refusé');
select th.as_user(th.u(4)); select th.check_true((select count(*) from public.sec_contacts) = 0, 'contacts invisibles aux autres');

-- ===== Partage =====
select th.as_user(th.u(1)); select th.keep('b1', public.carpool_book(th.u(5)::uuid, 1));
select th.as_user(th.u(3)); select th.keep('b3', public.carpool_book(th.u(5)::uuid, 1));
select th.expect_error(format($q$select public.sec_share('covoiturage', %L)$q$, th.id('b1')), 'introuvable', 'partager le trajet d''un autre : refusé');
select th.as_user(th.u(1)); select set_config('th.tok', public.sec_share('covoiturage', th.id('b1')), false);
select th.check_true(public.sec_share('covoiturage', th.id('b1')) = current_setting('th.tok') and length(current_setting('th.tok')) = 64, 'un seul lien, long et imprévisible');
set role anon; select th.as_user(null);
select th.check_true((select traveller = 'Awa' and driver = 'Koffi' and label = 'Covoiturage Abidjan → Bouaké' and status = 'confirmee' from public.sec_shared(current_setting('th.tok'))), 'lien public : trajet et prénoms');
select th.check_true((select row(s)::text not like '%+225%' and row(s)::text not like '%Passagère%' from public.sec_shared(current_setting('th.tok')) s), 'lien public : ni téléphone ni nom de famille');
select th.check_true((select count(*) from public.sec_shared('x')) = 0, 'mauvais lien : rien');
select th.expect_error($q$select * from public.sec_shares$q$, 'permission denied', 'visiteur : liste des liens illisible');
select th.expect_error($q$select public.sec_sos_send()$q$, 'permission denied', 'SOS : connexion requise');
set role authenticated; select th.as_user(th.u(3)); select public.sec_unshare(current_setting('th.tok'));
select th.check_true((select count(*) from public.sec_shared(current_setting('th.tok'))) = 1, 'un autre ne peut pas couper le lien');
select th.as_user(th.u(1)); select public.sec_unshare(current_setting('th.tok'));
select th.check_true((select count(*) from public.sec_shared(current_setting('th.tok'))) = 0, 'lien coupé par son propriétaire');

-- ===== SOS =====
select th.keep('s', public.sec_sos_send('covoiturage', th.id('b1')));
select th.expect(9, 'sos:', 'ALERTE SOS : Awa Passagère | Covoiturage Abidjan → Bouaké | /admin/securite', 'SOS : équipe alertée');
select th.check_true(public.sec_sos_send(null, null, 5.32, -4.01, 20) = th.id('s'), 'SOS : une seule alerte ouverte');
select th.check_true((select lat = 5.32 and trip_label is not null from public.sec_sos), 'SOS : la position complète la même alerte');
select public.sec_sos_send(null, null, 999, 0, 1);
select th.check_true((select lat = 5.32 from public.sec_sos), 'SOS : position absurde ignorée, l''alerte reste');
select th.as_user(th.u(4)); select th.check_true((select count(*) from public.sec_sos) = 0, 'SOS invisible aux autres');
select th.expect_error(format($q$select public.sec_sos_close(%L, 'ok')$q$, th.id('s')), 'Réservé', 'SOS : clôture réservée à l''équipe');
select th.as_user(th.u(8)); select th.check_true((select count(*) from public.sec_sos) = 0, 'SOS : finance n''a pas la position');
select th.as_user(th.u(9)); select th.expect_error(format($q$select public.sec_sos_close(%L, ' ')$q$, th.id('s')), 'fait', 'SOS : note obligatoire');
select public.sec_sos_close(th.id('s'), 'Appelée, tout va bien');
select th.as_user(th.u(1)); select public.sec_sos_send(null, null, 5.3, -4, 10); select public.sec_sos_cancel();
select th.check_true((select lat is null from public.sec_sos where status = 'annulee'), 'SOS annulé : position effacée');
select th.as_user(th.u(9)); select public.sec_sos_send(); reset role;
select th.expect(9, 'sos:', 'ALERTE SOS : Admin%Sans trajet%', 'SOS sans trajet, même d''un membre de l''équipe'); set role authenticated; select public.sec_sos_cancel();

-- ===== Signalement covoiturage : conducteur absent, argent encore gardé =====
select th.as_user(th.u(1));
select th.expect_error(format($q$select public.sec_report('covoiturage', %L, 'absent', 'Le conducteur n''est pas venu')$q$, th.id('b1')), 'heure du départ', 'pas de signalement avant le départ');
reset role; update public.carpool_trips set departs_at = now() - interval '2 hours' where id = th.u(5)::uuid; set role authenticated;
select th.as_user(th.u(4)); select th.expect_error(format($q$select public.sec_report('covoiturage', %L, 'absent', 'Je n''y étais pas du tout')$q$, th.id('b1')), 'introuvable', 'un tiers ne peut pas signaler');
select th.as_user(th.u(1)); select th.check_true(public.sec_report('covoiturage', th.id('b1'), 'absent', 'Le conducteur n''est pas venu') like 'SIG-%', 'signalement envoyé');
select th.expect_error(format($q$select public.sec_report('covoiturage', %L, 'retard', 'Encore un message ici')$q$, th.id('b1')), 'déjà signalé', 'un signalement par personne et par trajet');
reset role; select th.keep('i1', (select id from public.sec_incidents where object_id = th.id('b1'))); set role authenticated;
select th.as_user(th.u(2)); select th.check_true((select count(*) from public.sec_incidents) = 0, 'la personne visée ne voit pas qui a signalé');
select th.check_true(public.carpool_complete_trip(th.u(5)::uuid) = 4600, 'fin de trajet : seul le passager sans litige est réglé');
reset role; select th.check_true(th.bal(2) = 4600 and (select status = 'confirmee' from public.carpool_bookings where id = th.id('b1')), 'l''argent du passager qui a signalé reste gardé'); set role authenticated;
select th.expect_error(format($q$select public.sec_decide(%L, true, 5000, false, 'x')$q$, th.id('i1')), 'Réservé', 'décision réservée à l''équipe');
select th.as_user(th.u(9)); select th.expect_error(format($q$select public.sec_decide(%L, true, 5001, false, 'Absent')$q$, th.id('i1')), '0 à 5000', 'remboursement plafonné au montant payé');
select public.sec_decide(th.id('i1'), true, 5000, false, 'Conducteur absent');
reset role; select th.check_true(th.bal(1) = 100000 and th.bal(2) = 4600 and (select status = 'annulee_conducteur' and refunded_fcfa = 5000 from public.carpool_bookings where id = th.id('b1')), 'passager remboursé en entier, conducteur non payé');
select th.expect(1, 'signalement:', 'Signalement confirmé : 5 000 FCFA remboursés%Conducteur absent%', 'le passager est prévenu');
select th.expect(2, 'signalement:', 'Un signalement vous concernant%', 'le conducteur est prévenu');
set role authenticated; select th.as_user(th.u(9)); select th.expect_error(format($q$select public.sec_decide(%L, true, 5000, false, 'x')$q$, th.id('i1')), 'déjà traité', 'pas de double remboursement');

-- ===== Signalement rejeté sur argent gardé : le conducteur est payé =====
reset role;
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa) values (th.u(6)::uuid, th.u(2)::uuid, 'Abidjan', 'Korhogo', now() + interval '1 day', 3, 5000);
set role authenticated; select th.as_user(th.u(3)); select th.keep('b6', public.carpool_book(th.u(6)::uuid, 1)); reset role;
update public.carpool_trips set departs_at = now() - interval '1 hour' where id = th.u(6)::uuid; set role authenticated;
select th.as_user(th.u(3)); select public.sec_report('covoiturage', th.id('b6'), 'autre', 'Musique trop forte pendant le trajet');
select th.as_user(th.u(2)); select public.carpool_complete_trip(th.u(6)::uuid); reset role;
select th.keep('i6', (select id from public.sec_incidents where object_id = th.id('b6'))); set role authenticated; select th.as_user(th.u(9));
select public.sec_decide(th.id('i6'), false, 5000, true, 'Sans gravité'); reset role;
select th.check_true(th.bal(2) = 9200 and th.bal(3) = 90000 and (select status = 'terminee' and refunded_fcfa = 0 from public.carpool_bookings where id = th.id('b6')), 'rejet : conducteur payé net de 8 %, aucun remboursement');

-- ===== Notes =====
set role authenticated; select th.as_user(th.u(3)); select public.sec_rate(th.id('b3'), 4, 'Ponctuel');
select th.expect_error(format($q$select public.sec_rate(%L, 5)$q$, th.id('b3')), 'déjà noté', 'une seule note');
select th.as_user(th.u(1)); select th.expect_error(format($q$select public.sec_rate(%L, 1)$q$, th.id('b1')), 'terminé', 'pas de note sans trajet terminé');
select th.expect_error(format($q$select public.sec_rate(%L, 1)$q$, th.id('b3')), 'terminé', 'ni sur le trajet d''un autre');
select th.check_true((select stars = 4.0 and ratings = 1 from public.sec_driver_ratings(array[th.u(6)::uuid])), 'note du conducteur visible sur ses trajets');
select th.as_user(th.u(2)); select public.sec_rate(th.id('b3'), 5);
select th.check_true((select stars = 5.0 and rated from public.sec_passenger_ratings(array[th.u(5)::uuid]) where booking_id = th.id('b3')), 'le conducteur note le passager');
select th.as_user(th.u(4)); select th.check_true((select count(*) from public.sec_passenger_ratings(array[th.u(5)::uuid])) = 0 and (select count(*) from public.sec_ratings) = 0, 'notes des passagers réservées au conducteur');

-- ===== VTC : course payée, reprise au chauffeur =====
select th.as_user(th.u(3)); select th.keep('v', public.vtc_request('Plateau', 'Cocody', 'xl')); reset role; select set_config('th.pin', (select pin from public.vtc_rides where id = th.id('v')), false), set_config('th.p', (select price_fcfa::text from public.vtc_rides where id = th.id('v')), false);
set role authenticated; select th.as_user(th.u(2)); select public.vtc_accept(th.id('v')); select public.vtc_arrive(th.id('v')); select public.vtc_start(th.id('v'), current_setting('th.pin'));
select th.as_user(th.u(3)); select public.sec_report('vtc', th.id('v'), 'comportement', 'Conduite très dangereuse'); reset role; select th.keep('iv', (select id from public.sec_incidents where object_id = th.id('v')));
set role authenticated; select th.as_user(th.u(9)); select th.expect_error(format($q$select public.sec_decide(%L, true, 0, false, 'x')$q$, th.id('iv')), 'fin de la course', 'décision après la course seulement');
select th.as_user(th.u(2)); select public.vtc_complete(th.id('v')); reset role; select set_config('th.b', th.bal(2)::text, false);
update public.profile_roles set status = 'suspendu' where profile_id = th.u(2)::uuid and role = 'conducteur_covoiturage'; update public.profile_roles set status = 'actif' where profile_id = th.u(2)::uuid;
set role authenticated; select th.as_user(th.u(9)); select public.sec_decide(th.id('iv'), true, current_setting('th.p')::int, true, 'Conduite dangereuse'); reset role;
select th.check_true(th.bal(3) = 90000 and th.bal(2) = current_setting('th.b')::bigint - round(current_setting('th.p')::int * 0.92), 'VTC : passager remboursé, part du chauffeur reprise');
select th.check_true((select count(*) from public.profile_roles where profile_id = th.u(2)::uuid and status = 'suspendu') = 0, 'un seul signalement confirmé par service : pas de suspension');
insert into public.sec_incidents (ref, service, object_id, trip_label, reporter_id, target_id, by_passenger, kind, description, status, decided_at) values ('SIG-OLD', 'vtc', gen_random_uuid(), 'VTC ancien', th.u(1)::uuid, th.u(2)::uuid, true, 'retard', 'Ancien signalement', 'confirme', now() - interval '1 month');
set role authenticated; select th.as_user(th.u(3)); select th.keep('v2', public.vtc_request('Plateau', 'Cocody', 'xl')); select th.as_user(th.u(2)); select public.vtc_accept(th.id('v2')); select public.vtc_arrive(th.id('v2')); reset role;
select set_config('th.pin', (select pin from public.vtc_rides where id = th.id('v2')), false); set role authenticated; select public.vtc_start(th.id('v2'), current_setting('th.pin')); select public.vtc_complete(th.id('v2'));
select th.as_user(th.u(3)); select public.sec_report('vtc', th.id('v2'), 'retard', 'Trente minutes de retard'); reset role; select th.keep('iv2', (select id from public.sec_incidents where object_id = th.id('v2')));
set role authenticated; select th.as_user(th.u(9)); select public.sec_decide(th.id('iv2'), true, 0, false, 'Retard confirmé'); reset role;
select th.check_true((select status = 'suspendu' from public.profile_roles where profile_id = th.u(2)::uuid and role = 'chauffeur_vtc') and not (select online from public.vtc_drivers where profile_id = th.u(2)::uuid), 'deux signalements confirmés : rôle suspendu et hors ligne');
select th.expect(2, 'role:chauffeur_vtc', 'Rôle suspendu%Deux signalements confirmés%', 'le chauffeur connaît le motif');
select th.check_true((select status = 'actif' from public.profile_roles where profile_id = th.u(2)::uuid and role = 'conducteur_covoiturage'), 'l''autre rôle n''est pas touché');

-- ===== Blocage =====
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa) values (th.u(7)::uuid, th.u(2)::uuid, 'Abidjan', 'Bouaké', now() + interval '2 days', 3, 5000);
set role authenticated; select th.as_user(th.u(4)); select th.expect_error($q$select * from public.sec_users()$q$, 'Réservé', 'liste des comptes : équipe seulement');
select th.expect_error($q$select public.sec_set_blocked(th.u(2)::uuid, true, 'x')$q$, 'Réservé', 'blocage : équipe seulement');
select th.as_user(th.u(9)); select th.check_true((select count(*) = 1 and min(confirmed_reports) = 4 from public.sec_users('koffi')), 'recherche par nom, avec signalements confirmés');
select th.check_true((select count(*) from public.sec_users('07 11 11 11 2')) = 1 and (select count(*) from public.sec_users('SECU3@')) = 1 and (select count(*) from public.sec_users('%')) = 0, 'recherche par téléphone et par e-mail');
select th.expect_error($q$select public.sec_set_blocked(th.u(9)::uuid, true, 'x')$q$, 'propre compte', 'pas son propre compte');
select th.expect_error($q$select public.sec_set_blocked(th.u(8)::uuid, true, 'x')$q$, 'équipe', 'pas un membre de l''équipe');
select th.expect_error($q$select public.sec_set_blocked(th.u(2)::uuid, true, ' ')$q$, 'Motif', 'motif obligatoire');
select public.sec_set_blocked(th.u(2)::uuid, true, 'Fraude'); reset role;
select th.expect(2, 'compte', 'Votre compte est bloqué | Fraude%', 'la personne bloquée est prévenue'); set role authenticated;
select th.as_user(th.u(2)); select th.check_true((select status = 'bloque' and blocked_reason = 'Fraude' from public.profiles), 'elle voit le motif');
select th.expect_error($q$select public.carpool_publish('Abidjan', 'Bouaké', now() + interval '2 days', 2, 5000, true)$q$, 'bloqué', 'bloqué : ne publie plus');
select th.expect_error($q$update public.profiles set status = 'actif'$q$, 'permission denied', 'ne peut pas se débloquer');
select th.as_user(th.u(3)); select th.expect_error($q$select public.carpool_book(th.u(7)::uuid, 1)$q$, 'plus disponible', 'on ne réserve plus chez une personne bloquée');
select th.as_user(th.u(9)); select public.sec_set_blocked(th.u(2)::uuid, false, null);
select th.as_user(th.u(3)); select th.check_true(public.carpool_book(th.u(7)::uuid, 1) is not null, 'débloqué : réservation de nouveau possible');
select th.expect_error($q$select * from public.sec_trip('vtc', th.id('v'), th.u(3)::uuid)$q$, 'permission denied', 'fonction interne fermée');
select th.expect_error($q$insert into public.sec_ratings values (th.id('b6'), th.u(3)::uuid, th.u(2)::uuid, true, 5, null, now())$q$, 'permission denied', 'écriture directe interdite');
reset role;
select th.check_true((select count(*) from public.admin_log where actor_id = th.u(9)::uuid) >= 7, 'toutes les décisions sont au journal');
select th.check_true((select sum(balance_fcfa) from public.wallets where profile_id in (select th.u(n)::uuid from unnest(array[1,2,3]) n)) = (select sum(amount_fcfa) from public.wallet_entries where profile_id in (select th.u(n)::uuid from unnest(array[1,2,3]) n)), 'soldes égaux au journal du Wallet');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 13 PASSENT ==='; end $$;
