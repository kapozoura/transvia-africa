-- Tests réels du Lot 12 (Notifications).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000121' || n::text $$;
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
select th.u(n)::uuid, 'notif' || n || '@test.ci', jsonb_build_object('full_name', nm)
from (values (1,'Client N'),(2,'Pro N'),(3,'Pro B'),(4,'Tiers N'),(9,'Admin12')) x(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
insert into public.profile_roles (profile_id, role, status) select th.u(n)::uuid, r::transvia_role, 'actif'
from (values (2,'chauffeur_vtc'),(3,'chauffeur_vtc'),(2,'chauffeur_fret'),(3,'chauffeur_fret'),(2,'loueur')) x(n, r);
select th.as_user(null);

-- ===== VTC, par les vraies fonctions =====
insert into public.vtc_vehicles (owner_id, plate, model, category, approved) values (th.u(2)::uuid, 'N1', 'Yaris', 'eco', true), (th.u(3)::uuid, 'N2', 'Classe C', 'premium', true);
insert into public.vtc_drivers (profile_id, vehicle_id, online, zone) select owner_id, id, true, 'Plateau' from public.vtc_vehicles where plate in ('N1', 'N2');
select public.wallet_post(th.u(1)::uuid, 200000, 'recharge_simulee', 'essai', null);
set role authenticated; select th.as_user(th.u(1));
select th.keep('v', public.vtc_request('Plateau', 'Cocody', 'eco'));
select th.expect(2, 'offre-vtc:', 'Nouvelle course VTC | Plateau → Cocody,%FCFA | /vtc/chauffeur', 'VTC : le chauffeur en ligne est prévenu');
select th.check_true(th.last(3, 'offre-vtc') is null, 'VTC : pas le chauffeur d''une autre catégorie');
select th.check_true(th.last(1, 'vtc') is null, 'pas de notification pour sa propre action');
select th.as_user(th.u(2)); select public.vtc_accept(th.id('v'));
select th.check_true(th.last(2, 'offre-vtc') is null, 'VTC : l''offre prise disparaît');
select th.expect(1, 'vtc:', 'Un chauffeur arrive |%', 'VTC : le client sait qu''un chauffeur arrive');
select public.vtc_arrive(th.id('v'));
select th.expect(1, 'vtc:', 'Votre chauffeur est arrivé%| /vtc', 'VTC : chauffeur arrivé');
reset role; select th.check_true((select count(*) from public.notifications where profile_id = th.u(1)::uuid and topic like 'vtc:%') = 1, 'une seule notification non lue par dossier');
set role authenticated; select th.as_user(th.u(1)); select public.vtc_cancel_ride(th.id('v'));
select th.expect(2, 'vtc:', 'Le passager a annulé%', 'VTC : le chauffeur sait que c''est annulé');
select th.keep('v2', public.vtc_request('Plateau', 'Cocody', 'eco')); reset role;
update public.vtc_rides set created_at = now() - interval '1 hour' where id = th.id('v2');
set role authenticated; select th.as_user(th.u(1)); select public.vtc_sweep();
select th.expect(1, 'vtc:', 'Aucun chauffeur disponible%', 'VTC : expiration signalée même à la personne qui ouvre la page');

-- ===== Lecture et droits =====
select th.check_true((select count(*) from public.notifications) = (select count(*) from public.notifications where profile_id = th.u(1)::uuid) and (select count(*) from public.notifications) > 0, 'chacun ne lit que ses notifications');
reset role; select set_config('th.n', (select max(id)::text from public.notifications where profile_id = th.u(2)::uuid), false); set role authenticated; select th.as_user(th.u(1));
select th.check_true(public.notif_read(current_setting('th.n')::bigint) is null, 'impossible d''ouvrir celle d''un autre');
reset role; select th.check_true((select read_at is null from public.notifications where id = current_setting('th.n')::bigint), 'ni de la marquer lue'); set role authenticated;
select th.as_user(th.u(2)); select th.check_true(public.notif_read(current_setting('th.n')::bigint) = '/vtc/chauffeur', 'ouvrir : lue et bon lien');
select th.as_user(th.u(1)); select public.notif_read();
select th.check_true((select count(*) from public.notifications where read_at is null) = 0, 'tout marquer comme lu');
select th.expect_error($q$select public.notif_send(th.u(2)::uuid, 'x', 'Faux', 'x', '/vtc')$q$, 'permission denied', 'personne ne peut fabriquer une notification');
select th.expect_error($q$insert into public.notifications (profile_id, topic, title, link) values (th.u(1)::uuid, 'x', 'x', '/vtc')$q$, 'permission denied', 'écriture directe interdite');
set role anon; select th.as_user(null);
select th.expect_error($q$select * from public.notifications$q$, 'permission denied', 'visiteur : rien');
reset role;

-- ===== Autres services : changements d'état directs =====
insert into public.carpool_trips (id, driver_id, origin, destination, departs_at, seats_total, price_fcfa) values (th.u(5)::uuid, th.u(2)::uuid, 'Abidjan', 'Bouaké', now() + interval '3 days', 3, 5000);
insert into public.carpool_bookings (id, trip_id, passenger_id, seats, amount_fcfa, status) values (th.u(5)::uuid, th.u(5)::uuid, th.u(1)::uuid, 1, 5000, 'en_attente');
select th.expect(2, 'covoiturage:', 'Demande de covoiturage à accepter | Abidjan → Bouaké,%', 'covoiturage : demande au conducteur');
update public.carpool_bookings set status = 'confirmee' where id = th.u(5)::uuid;
select th.expect(1, 'covoiturage:', 'Covoiturage confirmé%', 'covoiturage : confirmation au passager');
update public.carpool_bookings set status = 'annulee_conducteur', refunded_fcfa = 5000 where id = th.u(5)::uuid;
select th.expect(1, 'covoiturage:', 'Le conducteur a annulé%Remboursé : 5 000 FCFA%', 'covoiturage : annulation et montant');

insert into public.bus_companies (id, owner_id, name) values (th.u(5)::uuid, th.u(2)::uuid, 'Cie N');
insert into public.bus_vehicles (id, company_id, plate, model, seats) values (th.u(5)::uuid, th.u(5)::uuid, 'BN1', 'Coaster', 30);
select th.expect(9, 'valider:', 'Véhicule à valider | Coaster BN1 | /admin', 'équipe : véhicule à valider');
alter table public.bus_vehicles disable trigger doc_guard; update public.bus_vehicles set approved = true where id = th.u(5)::uuid; alter table public.bus_vehicles enable trigger doc_guard;
select th.expect(2, 'valider:', 'Validé par Transvia : Coaster BN1%| /autocar/compagnie', 'propriétaire : véhicule validé');
insert into public.bus_departures (id, company_id, vehicle_id, driver_id, origin, destination, departs_at, arrives_at, price_fcfa)
values (th.u(5)::uuid, th.u(5)::uuid, th.u(5)::uuid, th.u(3)::uuid, 'Abidjan', 'Bouaké', now() + interval '2 days', now() + interval '2 days 5 hours', 6000);
select th.expect(3, 'depart:', 'Un départ vous est confié%', 'autocar : chauffeur prévenu');
insert into public.bus_bookings (id, ref, departure_id, passenger_id, total_fcfa) values (th.u(5)::uuid, 'TVA-N1', th.u(5)::uuid, th.u(1)::uuid, 6000);
select th.expect(2, 'autocar:', 'Nouveau billet vendu%TVA-N1%', 'autocar : compagnie prévenue');
update public.bus_departures set delay_min = 45 where id = th.u(5)::uuid;
select th.expect(1, 'autocar:', 'Autocar retardé de 45 min%', 'autocar : voyageur prévenu du retard');

insert into public.colis_parcels (id, ref, sender_id, departure_id, recipient_name, recipient_phone, weight_kg, size, declared_value_fcfa, transport_fcfa, insurance_fcfa, total_fcfa, otp)
values (th.u(5)::uuid, 'TVC-N1', th.u(1)::uuid, th.u(5)::uuid, 'Awa', '0700000000', 3, 'petit', 5000, 2000, 200, 2200, '123456');
select th.expect(2, 'colis:', 'Nouveau colis%', 'colis : gare prévenue');
update public.colis_parcels set status = 'arrive' where id = th.u(5)::uuid;
select th.expect(1, 'colis:', 'Colis arrivé%', 'colis : arrivée signalée');
select th.check_true((select bool_and(body not like '%123456%') from public.notifications), 'le code de retrait ne figure dans aucune notification');
insert into public.colis_claims (id, parcel_id, claimant_id, kind, description) values (th.u(5)::uuid, th.u(5)::uuid, th.u(1)::uuid, 'retard', 'En retard');
select th.expect(9, 'reclamation:', 'Réclamation colis%', 'équipe : réclamation');
update public.colis_claims set status = 'rejetee', decision_note = 'Hors délai' where id = th.u(5)::uuid;
select th.expect(1, 'reclamation:', 'Réclamation refusée | Colis TVC-N1. Hors délai%', 'colis : décision au client');
update public.bus_departures set status = 'annule' where id = th.u(5)::uuid;
select th.expect(3, 'depart:', 'Départ annulé%', 'autocar : chauffeur prévenu de l''annulation');
update public.bus_bookings set status = 'annule_compagnie', refunded_fcfa = 6000 where id = th.u(5)::uuid;
select th.expect(1, 'autocar:', 'Départ annulé par la compagnie%6 000 FCFA%', 'autocar : voyageur remboursé');

insert into public.fret_trucks (id, owner_id, plate, model, truck_type, volume_m3, payload_kg, approved)
values (th.u(5)::uuid, th.u(2)::uuid, 'FN1', 'Actros', 'plateau', 60, 20000, true), (th.u(6)::uuid, th.u(3)::uuid, 'FN2', 'Petit', 'plateau', 10, 1000, true);
insert into public.fret_missions (id, ref, shipper_id, origin, destination, pickup_address, delivery_address, pickup_date, cargo_type, truck_type, description, weight_kg, volume_m3, recipient_name, recipient_phone, km, price_fcfa, otp)
values (th.u(5)::uuid, 'TVF-N1', th.u(1)::uuid, 'Abidjan', 'Bouaké', 'Port', 'Zone', public.doc_today() + 2, 'btp', 'plateau', 'Ciment', 8000, 20, 'Koffi', '0700000000', 350, 250000, '654321');
select th.expect(2, 'offre-fret:', 'Nouvelle mission de fret%250 000 FCFA%', 'fret : chauffeur au camion adapté prévenu');
select th.check_true(th.last(3, 'offre-fret') is null, 'fret : pas celui dont le camion est trop petit');
alter table public.fret_missions disable trigger doc_activity;
update public.fret_missions set status = 'acceptee', driver_id = th.u(2)::uuid, truck_id = th.u(5)::uuid where id = th.u(5)::uuid;
alter table public.fret_missions enable trigger doc_activity;
select th.expect(1, 'fret:', 'Un chauffeur a accepté%', 'fret : client prévenu'); select th.check_true(th.last(2, 'offre-fret') is null, 'fret : offre retirée');
update public.fret_missions set status = 'annulee' where id = th.u(5)::uuid;
select th.expect(2, 'fret:', 'Mission annulée par le client%', 'fret : chauffeur prévenu');

insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa) values (th.u(5)::uuid, th.u(2)::uuid, 'voiture', 'LN1', 'Duster', 'Abidjan', 'Cocody', 30000, 100000);
insert into public.rental_bookings (id, ref, vehicle_id, owner_id, renter_id, start_date, end_date, with_driver, rental_fcfa, deposit_fcfa, handover_code)
values (th.u(5)::uuid, 'TVL-N1', th.u(5)::uuid, th.u(2)::uuid, th.u(1)::uuid, public.doc_today() + 2, public.doc_today() + 3, false, 60000, 100000, '1111');
select th.expect(2, 'location:', 'Demande de location%Duster%', 'location : loueur prévenu');
update public.rental_bookings set status = 'acceptee' where id = th.u(5)::uuid; select th.expect(1, 'location:', 'Location acceptée%', 'location : locataire prévenu');
update public.rental_bookings set status = 'en_cours' where id = th.u(5)::uuid; update public.rental_bookings set return_declared_at = now() where id = th.u(5)::uuid;
select th.expect(2, 'location:', 'Retour déclaré%', 'location : retour déclaré');
update public.rental_bookings set status = 'litige' where id = th.u(5)::uuid;
select th.expect(9, 'location:', 'Litige%', 'équipe : litige'); select th.expect(1, 'location:', 'Litige ouvert%', 'location : l''autre partie prévenue');

insert into public.tp_operators (profile_id, name) values (th.u(2)::uuid, 'Op N');
insert into public.tp_lines (id, operator_id, code, mode, first_time, last_time, frequency_min, fare_fcfa) values (th.u(5)::uuid, th.u(2)::uuid, 'N12', 'bus', '05:00', '22:00', 15, 200);
select th.expect(9, 'valider:', 'Ligne à valider | Ligne N12%', 'équipe : ligne à valider');
update public.tp_lines set status = 'refusee', reason = 'Tarif à revoir' where id = th.u(5)::uuid;
select th.expect(2, 'valider:', 'Refusé par Transvia : Ligne N12 | Tarif à revoir%', 'opérateur : ligne refusée avec motif');
insert into public.tp_favorites values (th.u(1)::uuid, th.u(5)::uuid);
insert into public.tp_alerts (line_id, disruption, message) values (th.u(5)::uuid, true, 'Route coupée');
select th.expect(1, 'ligne:', 'Perturbation sur la ligne N12 | Route coupée%', 'transports : abonnés prévenus');
select th.check_true(th.last(4, 'ligne') is null, 'transports : pas les autres');

insert into public.identity_checks (profile_id, doc_type, doc_number) values (th.u(4)::uuid, 'CNI', 'C1234567');
select th.expect(9, 'identite:', 'Identité à vérifier%', 'équipe : identité'); update public.identity_checks set status = 'refuse', reason = 'Photo floue' where profile_id = th.u(4)::uuid;
select th.expect(4, 'identite', 'Identité refusée | Photo floue%', 'identité refusée avec motif');
insert into public.profile_roles (profile_id, role) values (th.u(4)::uuid, 'loueur'); select th.expect(9, 'role:', 'Demande de rôle%', 'équipe : rôle');
update public.profile_roles set status = 'refuse', reason = 'Dossier vide' where profile_id = th.u(4)::uuid; select th.expect(4, 'role:', 'Rôle refusé%Dossier vide%', 'rôle refusé');
insert into public.documents (id, owner_id, subject, subject_ref, label, path, mime, size_bytes, review) values (th.u(5)::uuid, th.u(2)::uuid, 'role', 'loueur', 'Assurance', 'n/1', 'image/png', 1, 'a_verifier');
select th.expect(9, 'document:', 'Document renouvelé%', 'équipe : document'); update public.documents set review = 'refuse', review_reason = 'Illisible' where id = th.u(5)::uuid;
select th.expect(2, 'document:', 'Document refusé : Assurance | Illisible%', 'document refusé');
set role anon; select public.sup_create('autre', 'Bonjour à toute l''équipe', null, 'Awa', '0701020399'); reset role;
select th.expect(9, 'aide:', 'Message d''un utilisateur | Awa%/admin/messages', 'équipe : nouveau message');

-- Une notification en échec ne bloque pas l'opération.
alter table public.notifications add constraint th_panne check (title <> 'Validé par Transvia : Duster LN1') not valid;
alter table public.rental_vehicles disable trigger doc_guard; update public.rental_vehicles set status = 'publiee' where id = th.u(5)::uuid; alter table public.rental_vehicles enable trigger doc_guard;
select th.check_true((select status = 'publiee' from public.rental_vehicles where id = th.u(5)::uuid) and th.last(2, 'valider:') not like '%Duster%', 'panne de notification : l''opération passe quand même');
alter table public.notifications drop constraint th_panne;
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 12 PASSENT ==='; end $$;
