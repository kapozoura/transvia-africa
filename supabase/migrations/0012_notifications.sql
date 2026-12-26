-- Lot 12 — Notifications sur le site.
-- Créées par des déclencheurs sur les tables existantes : aucune fonction métier n'est modifiée, et une notification
-- qui échoue ne bloque jamais une réservation ou un paiement.

create table public.notifications (
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  topic text not null,                                        -- dossier concerné : une nouvelle étape remplace l'étape non lue
  title text not null,
  body text not null default '',
  link text not null check (link ~ '^/[a-z]'),                -- toujours une page du site
  read_at timestamptz,
  created_at timestamptz not null default now()
);
create index notifications_profile_idx on public.notifications (profile_id, id desc);
create index notifications_unread_idx on public.notifications (profile_id, topic) where read_at is null;
create index notifications_topic_idx on public.notifications (topic) where read_at is null;

-- p_force : prévenir aussi la personne à l'origine de l'opération (expiration constatée en ouvrant sa propre page).
create or replace function public.notif_send(p_to uuid, p_topic text, p_title text, p_body text, p_link text, p_force boolean default false) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_to is null or (p_to is not distinct from auth.uid() and not p_force) then return; end if;
  delete from public.notifications where profile_id = p_to and topic = p_topic and read_at is null;
  insert into public.notifications (profile_id, topic, title, body, link) values (p_to, p_topic, p_title, left(coalesce(p_body, ''), 300), p_link);
end;
$$;

create or replace function public.notif_team(p_topic text, p_title text, p_body text, p_link text default '/admin') returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in select id from public.profiles where staff_role in ('admin', 'fondateur') loop
    perform public.notif_send(r.id, p_topic, p_title, p_body, p_link);
  end loop;
end;
$$;

create or replace function public.notif_fcfa(p_amount bigint) returns text
language sql immutable set search_path = public as $$ select replace(to_char(p_amount, 'FM999,999,999,990'), ',', ' ') || ' FCFA' $$;
create or replace function public.notif_at(p_at timestamptz) returns text
language sql stable set search_path = public as $$ select to_char(p_at at time zone 'Africa/Abidjan', 'DD/MM à HH24:MI') $$;

create or replace function public.notif_on_change() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_new boolean := tg_op = 'INSERT'; v_topic text; v_what text; v_to uuid; v_trip public.carpool_trips; v_dep public.bus_departures; r record;
begin
  begin
    -- ---------- Covoiturage ----------
    if tg_table_name = 'carpool_bookings' then
      select * into v_trip from public.carpool_trips where id = new.trip_id;
      v_topic := 'covoiturage:' || new.id; v_what := v_trip.origin || ' → ' || v_trip.destination || ', ' || public.notif_at(v_trip.departs_at);
      if v_new then
        perform public.notif_send(v_trip.driver_id, v_topic, case when new.status = 'en_attente' then 'Demande de covoiturage à accepter' else 'Nouvelle réservation covoiturage' end,
          v_what || ' : ' || new.seats || ' place(s)', '/covoiturage/conducteur');
      elsif new.status = 'annulee_passager' then
        perform public.notif_send(v_trip.driver_id, v_topic, 'Un passager a annulé', v_what || ' : ' || new.seats || ' place(s) libérée(s)', '/covoiturage/conducteur');
      else
        perform public.notif_send(new.passenger_id, v_topic, case new.status when 'confirmee' then 'Covoiturage confirmé' when 'refusee' then 'Demande de covoiturage refusée'
          when 'annulee_conducteur' then 'Le conducteur a annulé le trajet' else 'Trajet terminé' end,
          v_what || case when new.refunded_fcfa > 0 then '. Remboursé : ' || public.notif_fcfa(new.refunded_fcfa) else '' end, '/covoiturage/reservations');
      end if;

    -- ---------- Autocar ----------
    elsif tg_table_name = 'bus_bookings' then
      select * into v_dep from public.bus_departures where id = new.departure_id;
      v_topic := 'autocar:' || new.id; v_what := v_dep.origin || ' → ' || v_dep.destination || ', ' || public.notif_at(v_dep.departs_at) || ' (' || new.ref || ')';
      if v_new or new.status = 'annule' then
        select owner_id into v_to from public.bus_companies where id = v_dep.company_id;
        perform public.notif_send(v_to, v_topic, case when v_new then 'Nouveau billet vendu' else 'Billet annulé par le voyageur' end, v_what, '/autocar/compagnie');
      elsif new.status = 'annule_compagnie' then
        perform public.notif_send(new.passenger_id, v_topic, 'Départ annulé par la compagnie', v_what || '. Remboursé : ' || public.notif_fcfa(new.refunded_fcfa), '/autocar/billets');
      end if;
    elsif tg_table_name = 'bus_departures' then
      v_what := new.origin || ' → ' || new.destination || ', ' || public.notif_at(new.departs_at);
      if new.driver_id is not null and (v_new or new.driver_id is distinct from old.driver_id) then
        perform public.notif_send(new.driver_id, 'depart:' || new.id, 'Un départ vous est confié', v_what, '/autocar/chauffeur');
      end if;
      if not v_new and new.driver_id is distinct from old.driver_id then
        perform public.notif_send(old.driver_id, 'depart:' || new.id, 'Ce départ ne vous est plus confié', v_what, '/autocar/chauffeur');
      end if;
      if not v_new and new.status = 'annule' and old.status <> 'annule' then
        perform public.notif_send(new.driver_id, 'depart:' || new.id, 'Départ annulé', v_what, '/autocar/chauffeur');
      end if;
      if not v_new and new.delay_min <> old.delay_min then
        for r in select id, passenger_id from public.bus_bookings where departure_id = new.id and status in ('confirme', 'embarque') loop
          perform public.notif_send(r.passenger_id, 'autocar:' || r.id, case when new.delay_min = 0 then 'Votre autocar est de nouveau à l''heure' else 'Autocar retardé de ' || new.delay_min || ' min' end, v_what, '/autocar/billets');
        end loop;
      end if;

    -- ---------- VTC ----------
    elsif tg_table_name = 'vtc_rides' then
      v_topic := 'vtc:' || new.id; v_what := new.pickup || ' → ' || new.dropoff || ', ' || public.notif_fcfa(new.price_fcfa);
      if v_new then
        for r in select d.profile_id from public.vtc_drivers d join public.vtc_vehicles v on v.id = d.vehicle_id and v.approved and v.category = new.category
                 where d.online and d.profile_id <> new.passenger_id
                   and not exists (select 1 from public.vtc_rides x where x.driver_id = d.profile_id and x.status in ('acceptee', 'arrivee', 'en_cours'))
                 order by (d.zone = new.pickup) desc, d.updated_at desc limit 50 loop
          perform public.notif_send(r.profile_id, 'offre-' || v_topic, 'Nouvelle course VTC', v_what, '/vtc/chauffeur');
        end loop;
      else
        if old.status = 'demande' then delete from public.notifications where topic = 'offre-' || v_topic and read_at is null; end if;
        if new.status = 'annulee_passager' then
          perform public.notif_send(new.driver_id, v_topic, 'Le passager a annulé la course', v_what, '/vtc/chauffeur');
        else
          perform public.notif_send(new.passenger_id, v_topic, case new.status when 'acceptee' then 'Un chauffeur arrive' when 'arrivee' then 'Votre chauffeur est arrivé'
            when 'en_cours' then 'Course démarrée' when 'terminee' then 'Course terminée : notez votre chauffeur'
            when 'annulee_chauffeur' then 'Le chauffeur a annulé : vous êtes remboursé' else 'Aucun chauffeur disponible : vous êtes remboursé' end, v_what, '/vtc', new.status = 'expiree');
        end if;
      end if;

    -- ---------- Colis ----------
    elsif tg_table_name = 'colis_parcels' then
      v_topic := 'colis:' || new.id; v_what := 'Colis ' || new.ref || ' pour ' || new.recipient_name;
      if v_new or (new.status = 'annule' and new.sender_id is not distinct from auth.uid()) then
        select c.owner_id into v_to from public.bus_departures d join public.bus_companies c on c.id = d.company_id where d.id = new.departure_id;
        perform public.notif_send(v_to, v_topic, case when v_new then 'Nouveau colis à recevoir en gare' else 'Envoi de colis annulé' end, v_what, '/colis/gare');
      else
        perform public.notif_send(new.sender_id, v_topic, case new.status when 'depose' then 'Colis déposé en gare' when 'en_transit' then 'Colis en route'
          when 'arrive' then 'Colis arrivé : à retirer avec le code' when 'livre' then 'Colis remis au destinataire' else 'Envoi annulé : vous êtes remboursé' end, v_what, '/colis');
      end if;
    elsif tg_table_name = 'colis_claims' then
      select 'Colis ' || ref into v_what from public.colis_parcels where id = new.parcel_id;
      if v_new then perform public.notif_team('reclamation:' || new.id, 'Réclamation colis à traiter', v_what);
      else
        perform public.notif_send(new.claimant_id, 'reclamation:' || new.id, case when new.status = 'indemnisee' then 'Réclamation acceptée : ' || public.notif_fcfa(new.indemnity_fcfa) else 'Réclamation refusée' end,
          v_what || coalesce('. ' || new.decision_note, ''), '/colis');
      end if;

    -- ---------- Fret ----------
    elsif tg_table_name = 'fret_missions' then
      v_topic := 'fret:' || new.id; v_what := new.origin || ' → ' || new.destination || ', ' || public.notif_fcfa(new.price_fcfa) || ' (' || new.ref || ')';
      if new.status = 'disponible' then
        for r in select distinct t.owner_id from public.fret_trucks t join public.profile_roles p on p.profile_id = t.owner_id and p.role = 'chauffeur_fret' and p.status = 'actif'
                 where t.approved and t.truck_type = new.truck_type and t.payload_kg >= new.weight_kg and t.volume_m3 >= new.volume_m3 and t.owner_id <> new.shipper_id limit 200 loop
          perform public.notif_send(r.owner_id, 'offre-' || v_topic, 'Nouvelle mission de fret', v_what || ', enlèvement le ' || to_char(new.pickup_date, 'DD/MM'), '/fret/chauffeur');
        end loop;
        if not v_new then perform public.notif_send(new.shipper_id, v_topic, 'Le chauffeur s''est désisté', v_what || '. Nous cherchons un autre chauffeur', '/fret'); end if;
      else
        if old.status = 'disponible' then delete from public.notifications where topic = 'offre-' || v_topic and read_at is null; end if;
        if new.status = 'annulee' and old.status = 'acceptee' then
          perform public.notif_send(new.driver_id, v_topic, 'Mission annulée par le client', v_what, '/fret/chauffeur');
        else
          perform public.notif_send(new.shipper_id, v_topic, case new.status when 'acceptee' then 'Un chauffeur a accepté votre fret' when 'en_cours' then 'Marchandise en route'
            when 'livree' then 'Marchandise livrée' else 'Aucun chauffeur trouvé : vous êtes remboursé' end, v_what, '/fret', new.status = 'annulee' and new.pickup_date < public.doc_today());
        end if;
      end if;

    -- ---------- Location ----------
    elsif tg_table_name = 'rental_bookings' then
      select model into v_what from public.rental_vehicles where id = new.vehicle_id;
      v_topic := 'location:' || new.id; v_what := v_what || ', du ' || to_char(new.start_date, 'DD/MM') || ' au ' || to_char(new.end_date, 'DD/MM') || ' (' || new.ref || ')';
      if v_new then
        perform public.notif_send(new.owner_id, v_topic, 'Demande de location : répondez sous 24 h', v_what, '/location/loueur');
      elsif new.status = old.status then
        if new.return_declared_at is not null and old.return_declared_at is null then
          perform public.notif_send(new.owner_id, v_topic, 'Retour déclaré : vérifiez le véhicule sous 48 h', v_what, '/location/loueur');
        end if;
      else
        v_to := null;
        if new.status = 'litige' then perform public.notif_team(v_topic, 'Litige de location à trancher', v_what); end if;
        perform public.notif_send(new.renter_id, v_topic, case new.status when 'acceptee' then 'Location acceptée' when 'en_cours' then 'Véhicule remis : bonne route' when 'litige' then 'Litige ouvert sur votre location'
          when 'terminee' then 'Location terminée' when 'refusee' then 'Demande refusée : vous êtes remboursé' when 'expiree' then 'Pas de réponse du loueur : vous êtes remboursé' else 'Location annulée' end,
          v_what, '/location/mes-locations', new.status = 'expiree');
        if new.status not in ('acceptee', 'en_cours', 'refusee') then
          perform public.notif_send(new.owner_id, v_topic, case new.status when 'litige' then 'Litige ouvert sur une location' when 'terminee' then 'Location terminée et payée'
            when 'expiree' then 'Demande de location expirée' else 'Location annulée' end, v_what, '/location/loueur');
        end if;
      end if;

    -- ---------- Transports publics ----------
    elsif tg_table_name = 'tp_alerts' then
      if new.disruption then
        select code into v_what from public.tp_lines where id = new.line_id;
        for r in select profile_id from public.tp_favorites where line_id = new.line_id
                 union select holder_id from public.tp_passes where line_id = new.line_id and status = 'valide' and valid_until >= public.doc_today() limit 5000 loop
          perform public.notif_send(r.profile_id, 'ligne:' || new.line_id, 'Perturbation sur la ligne ' || v_what, new.message, '/transports');
        end loop;
      end if;

    -- ---------- Dossiers et équipe ----------
    elsif tg_table_name = 'identity_checks' then
      if new.status = 'en_attente' then perform public.notif_team('identite:' || new.profile_id, 'Identité à vérifier', new.doc_type);
      else perform public.notif_send(new.profile_id, 'identite', case when new.status = 'verifie' then 'Identité vérifiée' else 'Identité refusée' end, case when new.status = 'refuse' then new.reason end, '/compte');
      end if;
    elsif tg_table_name = 'profile_roles' then
      select label into v_what from public.role_catalog where role = new.role;
      if new.status = 'en_attente' then perform public.notif_team('role:' || new.id, 'Demande de rôle à valider', v_what);
      else perform public.notif_send(new.profile_id, 'role:' || new.role, case new.status when 'actif' then 'Rôle activé : ' when 'refuse' then 'Rôle refusé : ' else 'Rôle suspendu : ' end || v_what,
        case when new.status <> 'actif' then new.reason end, '/compte');
      end if;
    elsif tg_table_name = 'documents' then
      if new.review = 'a_verifier' then perform public.notif_team('document:' || new.id, 'Document renouvelé à vérifier', new.label);
      elsif new.review = 'refuse' then perform public.notif_send(new.owner_id, 'document:' || new.id, 'Document refusé : ' || new.label, new.review_reason, '/compte');
      end if;
    elsif tg_table_name = 'support_tickets' then
      if new.status = 'ouverte' then perform public.notif_team('aide:' || new.id, 'Message d''un utilisateur', new.contact_name || ' (' || new.ref || ')', '/admin/messages');
      elsif new.status = 'repondue' then perform public.notif_send(new.profile_id, 'aide:' || new.id, 'L''équipe Transvia vous a répondu', new.ref, '/aide');
      end if;
    end if;
  exception when others then
    raise warning 'notification non envoyée (%) : %', tg_table_name, sqlerrm;
  end;
  return null;
end;
$$;

-- Véhicules : à valider pour l'équipe, puis décision pour le propriétaire.
create or replace function public.notif_on_vehicle() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_link text; v_ok boolean; v_reason text; v_name text;
begin
  begin
    if tg_table_name = 'tp_lines' then v_owner := new.operator_id; v_link := '/transports/operateur'; v_name := 'Ligne ' || new.code; v_reason := new.reason;
      v_ok := case new.status when 'publiee' then true when 'refusee' then false end;
    elsif tg_table_name = 'rental_vehicles' then v_owner := new.owner_id; v_link := '/location/loueur'; v_name := new.model || ' ' || new.plate; v_reason := new.reason;
      v_ok := case new.status when 'publiee' then true when 'refusee' then false end;
    else
      v_name := new.model || ' ' || new.plate; v_ok := case when tg_op = 'UPDATE' then new.approved end;
      if tg_table_name = 'bus_vehicles' then select owner_id into v_owner from public.bus_companies where id = new.company_id; v_link := '/autocar/compagnie';
      elsif tg_table_name = 'vtc_vehicles' then v_owner := new.owner_id; v_link := '/vtc/chauffeur';
      else v_owner := new.owner_id; v_link := '/fret/chauffeur';
      end if;
    end if;
    if v_ok is null then perform public.notif_team('valider:' || new.id, case when tg_table_name = 'tp_lines' then 'Ligne à valider' else 'Véhicule à valider' end, v_name);
    else perform public.notif_send(v_owner, 'valider:' || new.id, case when v_ok then 'Validé par Transvia : ' else 'Refusé par Transvia : ' end || v_name, case when not v_ok then v_reason end, v_link);
    end if;
  exception when others then
    raise warning 'notification non envoyée (%) : %', tg_table_name, sqlerrm;
  end;
  return null;
end;
$$;

do $$
declare t text;
begin
  foreach t in array array['carpool_bookings', 'bus_bookings', 'vtc_rides', 'colis_parcels', 'colis_claims', 'fret_missions', 'identity_checks', 'profile_roles', 'support_tickets'] loop
    execute format('create trigger notif_update after update on public.%I for each row when (new.status is distinct from old.status) execute function public.notif_on_change()', t);
  end loop;
  foreach t in array array['carpool_bookings', 'bus_bookings', 'bus_departures', 'vtc_rides', 'colis_parcels', 'colis_claims', 'fret_missions', 'rental_bookings', 'tp_alerts', 'identity_checks', 'profile_roles', 'documents', 'support_tickets'] loop
    execute format('create trigger notif_insert after insert on public.%I for each row execute function public.notif_on_change()', t);
  end loop;
  foreach t in array array['bus_vehicles', 'vtc_vehicles', 'fret_trucks', 'rental_vehicles', 'tp_lines'] loop
    execute format('create trigger notif_insert after insert on public.%I for each row execute function public.notif_on_vehicle()', t);
  end loop;
  foreach t in array array['bus_vehicles', 'vtc_vehicles', 'fret_trucks'] loop
    execute format('create trigger notif_update after update on public.%I for each row when (new.approved is distinct from old.approved) execute function public.notif_on_vehicle()', t);
  end loop;
  foreach t in array array['rental_vehicles', 'tp_lines'] loop
    execute format('create trigger notif_update after update on public.%I for each row when (new.status is distinct from old.status) execute function public.notif_on_vehicle()', t);
  end loop;
end $$;
create trigger notif_update after update on public.bus_departures for each row
  when (new.status is distinct from old.status or new.driver_id is distinct from old.driver_id or new.delay_min is distinct from old.delay_min) execute function public.notif_on_change();
create trigger notif_update after update on public.rental_bookings for each row
  when (new.status is distinct from old.status or new.return_declared_at is distinct from old.return_declared_at) execute function public.notif_on_change();
create trigger notif_update after update on public.documents for each row when (new.review is distinct from old.review) execute function public.notif_on_change();

-- ---------- Lecture ----------
-- Sans identifiant : tout marquer comme lu. Les notifications lues depuis plus de 90 jours sont effacées au passage.
create or replace function public.notif_read(p_id bigint default null) returns text
language plpgsql security definer set search_path = public as $$
declare v_link text;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  update public.notifications set read_at = now() where profile_id = auth.uid() and read_at is null and (p_id is null or id = p_id);
  delete from public.notifications where profile_id = auth.uid() and read_at < now() - interval '90 days';
  select link into v_link from public.notifications where id = p_id and profile_id = auth.uid();
  return v_link;
end;
$$;

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'notif\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname = 'notif_read' then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
alter table public.notifications enable row level security;
create policy notifications_select on public.notifications for select to authenticated using (profile_id = (select auth.uid()));
revoke all on public.notifications from anon, authenticated;
grant select (id, title, body, link, read_at, created_at, profile_id) on public.notifications to authenticated;
