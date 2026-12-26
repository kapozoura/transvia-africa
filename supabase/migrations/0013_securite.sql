-- Lot 13 — Sécurité et confiance : SOS, partage de trajet, contacts de confiance, signalements, notes du covoiturage,
-- blocage d'un compte et suspension d'un rôle par l'équipe.

create type sec_incident_status as enum ('ouvert', 'confirme', 'rejete');
alter table public.profiles add column blocked_reason text;

create table public.sec_contacts (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  name text not null check (length(trim(name)) between 2 and 60),
  phone text not null check (phone ~ '^\+?[0-9]{8,15}$'),
  created_at timestamptz not null default now(),
  unique (profile_id, phone)
);
create table public.sec_shares (
  token text primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  service text not null check (service in ('covoiturage', 'vtc', 'autocar')),
  object_id uuid not null,
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index sec_shares_profile_idx on public.sec_shares (profile_id, expires_at);
create table public.sec_sos (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id),
  service text, object_id uuid, trip_label text,              -- trajet en cours, s'il y en a un
  lat numeric(9,6) check (lat between -90 and 90),
  lng numeric(9,6) check (lng between -180 and 180),
  accuracy_m int,
  status text not null default 'ouverte' check (status in ('ouverte', 'annulee', 'traitee')),
  note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index sec_sos_one_open on public.sec_sos (profile_id) where status = 'ouverte';
create table public.sec_incidents (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique,
  service text not null check (service in ('covoiturage', 'vtc')),
  object_id uuid not null,                                    -- réservation de covoiturage ou course VTC
  trip_label text not null,
  reporter_id uuid not null references public.profiles(id),
  target_id uuid not null references public.profiles(id),
  by_passenger boolean not null,
  kind text not null check (kind in ('absent', 'retard', 'comportement', 'vehicule', 'objet_oublie', 'paiement', 'autre')),
  description text not null check (length(trim(description)) between 10 and 1000),
  status sec_incident_status not null default 'ouvert',
  refund_fcfa int not null default 0,
  charged_fcfa int not null default 0,                        -- part reprise sur le Wallet du conducteur
  decision_note text,
  decided_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  unique (object_id, reporter_id)
);
create index sec_incidents_target_idx on public.sec_incidents (target_id, status);
create table public.sec_ratings (
  booking_id uuid not null references public.carpool_bookings(id),
  rater_id uuid not null references public.profiles(id),
  target_id uuid not null references public.profiles(id),
  as_driver boolean not null,                                 -- la personne notée était le conducteur
  stars int not null check (stars between 1 and 5),
  comment text check (length(comment) <= 300),
  created_at timestamptz not null default now(),
  primary key (booking_id, rater_id)
);
create index sec_ratings_target_idx on public.sec_ratings (target_id, as_driver);

-- ---------- Trajet d'une personne (interne) ----------
create or replace function public.sec_trip(p_service text, p_object uuid, p_uid uuid)
returns table (passenger_id uuid, driver_id uuid, label text, departs_at timestamptz, status text)
language sql stable security definer set search_path = public as $$
  select b.passenger_id, t.driver_id, 'Covoiturage ' || t.origin || ' → ' || t.destination, t.departs_at, b.status::text
    from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id
   where p_service = 'covoiturage' and b.id = p_object and p_uid in (b.passenger_id, t.driver_id)
  union all
  select r.passenger_id, r.driver_id, 'VTC ' || r.pickup || ' → ' || r.dropoff || ' (' || r.ref || ')', r.created_at, r.status::text
    from public.vtc_rides r where p_service = 'vtc' and r.id = p_object and p_uid in (r.passenger_id, r.driver_id)
  union all
  select b.passenger_id, d.driver_id, 'Autocar ' || d.origin || ' → ' || d.destination || ' (' || b.ref || ')', d.departs_at, b.status::text
    from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id
   where p_service = 'autocar' and b.id = p_object and p_uid = b.passenger_id
$$;

-- ---------- Contacts de confiance ----------
create or replace function public.sec_contact_add(p_name text, p_phone text) returns void
language plpgsql security definer set search_path = public as $$
declare v_phone text := regexp_replace(coalesce(p_phone, ''), '[ .-]', '', 'g');
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if length(trim(coalesce(p_name, ''))) not between 2 and 60 then raise exception 'Indiquez le nom du contact'; end if;
  if v_phone !~ '^\+?[0-9]{8,15}$' then raise exception 'Numéro de téléphone invalide'; end if;
  if (select count(*) from public.sec_contacts where profile_id = auth.uid()) >= 5 then raise exception 'Cinq contacts maximum'; end if;
  insert into public.sec_contacts (profile_id, name, phone) values (auth.uid(), trim(p_name), v_phone);
exception when unique_violation then raise exception 'Ce numéro est déjà dans vos contacts';
end;
$$;
create or replace function public.sec_contact_remove(p_id uuid) returns void
language sql security definer set search_path = public as $$ delete from public.sec_contacts where id = p_id and profile_id = auth.uid() $$;

-- ---------- Partage de trajet ----------
create or replace function public.sec_share(p_service text, p_object uuid) returns text
language plpgsql security definer set search_path = public as $$
declare t record; v_token text;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into t from public.sec_trip(p_service, p_object, auth.uid());
  if not found or t.passenger_id is distinct from auth.uid() then raise exception 'Trajet introuvable'; end if;
  if t.status not in ('confirmee', 'confirme', 'embarque', 'acceptee', 'arrivee', 'en_cours') then raise exception 'Ce trajet n''est pas en cours : rien à partager'; end if;
  if t.departs_at < now() - interval '24 hours' then raise exception 'Ce trajet est terminé'; end if;
  select token into v_token from public.sec_shares where profile_id = auth.uid() and object_id = p_object and expires_at > now();
  if v_token is null then
    v_token := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
    insert into public.sec_shares (token, profile_id, service, object_id, expires_at) values (v_token, auth.uid(), p_service, p_object, t.departs_at + interval '24 hours');
  end if;
  return v_token;
end;
$$;
create or replace function public.sec_unshare(p_token text) returns void
language sql security definer set search_path = public as $$ delete from public.sec_shares where token = p_token and profile_id = auth.uid() $$;

-- Page publique : prénoms seulement, ni téléphone, ni code, ni prix.
create or replace function public.sec_shared(p_token text)
returns table (service text, traveller text, label text, departs_at timestamptz, status text, driver text, vehicle text, delay_min int, updated_at timestamptz)
language sql stable security definer set search_path = public as $$
  select s.service, split_part(p.full_name, ' ', 1), regexp_replace(t.label, ' \([^)]*\)$', ''), t.departs_at, t.status, nullif(split_part(d.full_name, ' ', 1), ''),
         coalesce((select v.model || ' ' || v.plate from public.vtc_rides r join public.vtc_vehicles v on v.id = r.vehicle_id where s.service = 'vtc' and r.id = s.object_id),
                  (select v.model || ' ' || v.plate from public.bus_bookings b join public.bus_departures x on x.id = b.departure_id join public.bus_vehicles v on v.id = x.vehicle_id where s.service = 'autocar' and b.id = s.object_id)),
         (select x.delay_min from public.bus_bookings b join public.bus_departures x on x.id = b.departure_id where s.service = 'autocar' and b.id = s.object_id), now()
    from public.sec_shares s join public.profiles p on p.id = s.profile_id
    cross join lateral public.sec_trip(s.service, s.object_id, s.profile_id) t
    left join public.profiles d on d.id = t.driver_id
   where s.token = p_token and s.expires_at > now()
$$;

-- ---------- SOS ----------
create or replace function public.sec_sos_send(p_service text default null, p_object uuid default null, p_lat numeric default null, p_lng numeric default null, p_accuracy int default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_label text; v_name text; v_new boolean := false; r record;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_lat not between -90 and 90 or p_lng not between -180 and 180 or p_lat is null or p_lng is null then p_lat := null; p_lng := null; p_accuracy := null; end if;
  if p_object is not null then select label into v_label from public.sec_trip(p_service, p_object, auth.uid()); end if;
  if v_label is null then p_service := null; p_object := null; end if;                      -- l'alerte part même sans trajet reconnu
  update public.sec_sos set lat = coalesce(p_lat, lat), lng = coalesce(p_lng, lng), accuracy_m = case when p_lat is not null then p_accuracy else accuracy_m end,
         service = coalesce(p_service, service), object_id = coalesce(p_object, object_id), trip_label = coalesce(v_label, trip_label), updated_at = now()
   where profile_id = auth.uid() and status = 'ouverte' returning id into v_id;
  if v_id is null then
    insert into public.sec_sos (profile_id, service, object_id, trip_label, lat, lng, accuracy_m) values (auth.uid(), p_service, p_object, v_label, p_lat, p_lng, p_accuracy) returning id into v_id;
    v_new := true;
  end if;
  select full_name into v_name from public.profiles where id = auth.uid();
  if v_new then
    for r in select id from public.profiles where staff_role in ('admin', 'fondateur') loop
      begin
        perform public.notif_send(r.id, 'sos:' || v_id, 'ALERTE SOS : ' || coalesce(nullif(v_name, ''), 'un utilisateur'), coalesce(v_label, 'Sans trajet indiqué'), '/admin/securite', true);
      exception when others then raise warning 'alerte SOS enregistrée, notification en échec : %', sqlerrm;
      end;
    end loop;
  end if;
  return v_id;
end;
$$;
create or replace function public.sec_sos_cancel() returns void
language sql security definer set search_path = public as $$
  update public.sec_sos set status = 'annulee', lat = null, lng = null, accuracy_m = null, updated_at = now() where profile_id = auth.uid() and status = 'ouverte'
$$;
create or replace function public.sec_sos_close(p_id uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare v_who uuid;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'Indiquez ce qui a été fait'; end if;
  update public.sec_sos set status = 'traitee', note = left(trim(p_note), 500), updated_at = now() where id = p_id and status = 'ouverte' returning profile_id into v_who;
  if not found then raise exception 'Alerte introuvable ou déjà traitée'; end if;
  perform public.log_admin('alerte SOS traitée', v_who, p_note);
end;
$$;

-- ---------- Signalements ----------
create or replace function public.sec_report(p_service text, p_object uuid, p_kind text, p_description text) returns text
language plpgsql security definer set search_path = public as $$
declare t record; v_ref text; v_id uuid; v_passenger boolean; v_target uuid;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_service is null or p_service not in ('covoiturage', 'vtc') then raise exception 'Service inconnu'; end if;
  if p_kind is null or p_kind not in ('absent', 'retard', 'comportement', 'vehicule', 'objet_oublie', 'paiement', 'autre') then raise exception 'Choisissez un motif'; end if;
  if length(trim(coalesce(p_description, ''))) not between 10 and 1000 then raise exception 'Décrivez le problème en 10 à 1 000 caractères'; end if;
  select * into t from public.sec_trip(p_service, p_object, auth.uid());
  if not found then raise exception 'Trajet introuvable'; end if;
  v_passenger := t.passenger_id = auth.uid(); v_target := case when v_passenger then t.driver_id else t.passenger_id end;
  if v_target is null then raise exception 'Aucun chauffeur n''avait pris cette course'; end if;
  if t.departs_at > now() then raise exception 'Le signalement s''ouvre à l''heure du départ. Avant, vous pouvez annuler'; end if;
  if t.departs_at < now() - interval '7 days' and t.status <> 'confirmee' then raise exception 'Signalement possible pendant 7 jours après le trajet'; end if;
  if t.status in ('en_attente', 'refusee', 'demande', 'expiree') then raise exception 'Ce trajet n''a pas été confirmé'; end if;
  v_ref := 'SIG-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  insert into public.sec_incidents (ref, service, object_id, trip_label, reporter_id, target_id, by_passenger, kind, description)
  values (v_ref, p_service, p_object, t.label, auth.uid(), v_target, v_passenger, p_kind, trim(p_description)) returning id into v_id;
  perform public.notif_team('signalement:' || v_id, 'Signalement à traiter', t.label, '/admin/securite');
  return v_ref;
exception when unique_violation then raise exception 'Vous avez déjà signalé ce trajet';
end;
$$;

-- Ce que l'équipe peut encore rembourser sur un signalement.
create or replace function public.sec_refund_max(p_incident uuid) returns int
language sql stable security definer set search_path = public as $$
  select case when not i.by_passenger then 0 when i.service = 'covoiturage' then (select amount_fcfa - refunded_fcfa from public.carpool_bookings where id = i.object_id)
              else (select price_fcfa - refunded_fcfa from public.vtc_rides where id = i.object_id) end
    from public.sec_incidents i where i.id = p_incident and public.is_moderator()
$$;

create or replace function public.sec_decide(p_incident uuid, p_confirm boolean, p_refund int, p_charge_driver boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare i public.sec_incidents; b public.carpool_bookings; t public.carpool_trips; r public.vtc_rides; v_refund int := 0; v_max int; v_charge int := 0; v_net int; v_comm int; v_held boolean := false; v_passenger uuid; v_driver uuid; v_role transvia_role;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'Motif de la décision obligatoire'; end if;
  select * into i from public.sec_incidents where id = p_incident for update;
  if not found or i.status <> 'ouvert' then raise exception 'Signalement introuvable ou déjà traité'; end if;
  if auth.uid() in (i.reporter_id, i.target_id) then raise exception 'Vous êtes concerné par ce signalement : un autre membre de l''équipe doit décider'; end if;
  if i.service = 'covoiturage' then
    select * into b from public.carpool_bookings where id = i.object_id for update;
    select * into t from public.carpool_trips where id = b.trip_id for update;
    v_passenger := b.passenger_id; v_driver := t.driver_id; v_held := b.status = 'confirmee'; v_net := b.driver_net_fcfa;      -- argent encore gardé
  else
    select * into r from public.vtc_rides where id = i.object_id for update;
    if r.status in ('acceptee', 'arrivee', 'en_cours') then raise exception 'Attendez la fin de la course pour décider'; end if;
    v_passenger := r.passenger_id; v_driver := coalesce(r.driver_id, case when i.by_passenger then i.target_id else i.reporter_id end); v_net := r.driver_net_fcfa;
  end if;
  if p_confirm then
    v_refund := coalesce(p_refund, 0); v_max := public.sec_refund_max(p_incident);
    if v_refund < 0 or v_refund > v_max then raise exception 'Remboursement de 0 à % FCFA', v_max; end if;
  end if;

  if v_held and (v_refund > 0 or t.status = 'termine') then                      -- le trajet n'a pas encore été payé au conducteur
    v_comm := round((b.amount_fcfa - v_refund) * 0.08); v_net := b.amount_fcfa - v_refund - v_comm;
    if v_refund > 0 then perform public.wallet_post(v_passenger, v_refund, 'remboursement', 'Signalement ' || i.ref || ' — ' || i.trip_label, auth.uid()); end if;
    if v_net > 0 then perform public.wallet_post(v_driver, v_net, 'revenu', i.trip_label, auth.uid()); end if;
    update public.carpool_bookings set status = case when v_refund = amount_fcfa then 'annulee_conducteur' else 'terminee' end::carpool_booking_status,
           refunded_fcfa = v_refund, driver_net_fcfa = v_net, commission_fcfa = v_comm, decided_at = now() where id = b.id;
  elsif v_refund > 0 then                                                        -- déjà payé : reprise au conducteur si demandée, le reste est à la charge de Transvia
    if p_charge_driver then
      select least(v_refund, v_net, balance_fcfa)::int into v_charge from public.wallets where profile_id = v_driver for update;
      v_charge := greatest(coalesce(v_charge, 0), 0);
      if v_charge > 0 then perform public.wallet_post(v_driver, -v_charge, 'ajustement_equipe', 'Signalement ' || i.ref || ' — ' || i.trip_label, auth.uid()); end if;
    end if;
    perform public.wallet_post(v_passenger, v_refund, 'remboursement', 'Signalement ' || i.ref || ' — ' || i.trip_label, auth.uid());
    if i.service = 'covoiturage' then update public.carpool_bookings set refunded_fcfa = refunded_fcfa + v_refund, driver_net_fcfa = driver_net_fcfa - v_charge where id = b.id;
    else update public.vtc_rides set refunded_fcfa = refunded_fcfa + v_refund, driver_net_fcfa = driver_net_fcfa - v_charge, updated_at = now() where id = r.id; end if;
  end if;

  update public.sec_incidents set status = case when p_confirm then 'confirme' else 'rejete' end::sec_incident_status, refund_fcfa = v_refund, charged_fcfa = v_charge,
         decision_note = left(trim(p_note), 500), decided_by = auth.uid(), decided_at = now() where id = p_incident;
  perform public.notif_send(i.reporter_id, 'signalement:' || i.id, case when p_confirm then 'Signalement confirmé' else 'Signalement non retenu' end || case when v_refund > 0 then ' : ' || public.notif_fcfa(v_refund) || ' remboursés' else '' end,
    i.trip_label || '. ' || trim(p_note), '/signalements');
  if p_confirm then
    perform public.notif_send(i.target_id, 'signalement:' || i.id, 'Un signalement vous concernant a été confirmé', i.trip_label || '. ' || trim(p_note), '/signalements');
    -- Conducteur : deux signalements confirmés en 6 mois suspendent le rôle ; l'équipe peut le réactiver.
    v_role := case when i.service = 'vtc' then 'chauffeur_vtc' else 'conducteur_covoiturage' end::transvia_role;
    if i.by_passenger and (select count(*) from public.sec_incidents where target_id = i.target_id and service = i.service and by_passenger and status = 'confirme' and decided_at > now() - interval '6 months') >= 2 then
      update public.profile_roles set status = 'suspendu', reason = 'Deux signalements confirmés', decided_at = now(), decided_by = auth.uid() where profile_id = i.target_id and role = v_role and status = 'actif';
      if found then perform public.log_admin('rôle ' || v_role || ' suspendu automatiquement', i.target_id, 'Deux signalements confirmés'); end if;
    end if;
  end if;
  perform public.log_admin('signalement ' || i.ref || case when p_confirm then ' confirmé, remboursé ' || v_refund else ' rejeté' end, i.target_id, p_note);
end;
$$;

-- Un passager qui a signalé le trajet n'est pas débité au profit du conducteur avant la décision de l'équipe.
create or replace function public.carpool_complete_trip(p_trip uuid) returns int
language plpgsql security definer set search_path = public as $$
declare t public.carpool_trips; r record; v_commission int; v_net int; v_total int := 0;
begin
  select * into t from public.carpool_trips where id = p_trip for update;
  if not found or t.driver_id is distinct from auth.uid() then raise exception 'Trajet introuvable'; end if;
  if t.status <> 'ouvert' then raise exception 'Trajet déjà clôturé'; end if;
  if t.departs_at > now() then raise exception 'Le trajet ne peut être terminé qu''après l''heure de départ'; end if;
  for r in select b.id, b.amount_fcfa, b.status from public.carpool_bookings b where b.trip_id = p_trip and b.status in ('en_attente', 'confirmee')
             and not exists (select 1 from public.sec_incidents i where i.object_id = b.id and i.by_passenger and i.status = 'ouvert') for update loop
    if r.status = 'en_attente' then   -- demande jamais acceptée : remboursée
      perform public.carpool_refund(r.id, r.amount_fcfa, 'refusee');
    else
      v_commission := round(r.amount_fcfa * 0.08);
      v_net := r.amount_fcfa - v_commission;
      perform public.wallet_post(t.driver_id, v_net, 'revenu', 'Covoiturage ' || t.origin || ' → ' || t.destination, auth.uid());
      update public.carpool_bookings set status = 'terminee', driver_net_fcfa = v_net, commission_fcfa = v_commission, decided_at = now() where id = r.id;
      v_total := v_total + v_net;
    end if;
  end loop;
  update public.carpool_trips set status = 'termine' where id = p_trip;
  return v_total;
end;
$$;

-- ---------- Notes du covoiturage ----------
create or replace function public.sec_rate(p_booking uuid, p_stars int, p_comment text default null) returns void
language plpgsql security definer set search_path = public as $$
declare t record;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_stars is null or p_stars not between 1 and 5 then raise exception 'Note de 1 à 5'; end if;
  select * into t from public.sec_trip('covoiturage', p_booking, auth.uid());
  if not found or t.status <> 'terminee' then raise exception 'Vous pourrez noter une fois le trajet terminé'; end if;
  insert into public.sec_ratings (booking_id, rater_id, target_id, as_driver, stars, comment)
  values (p_booking, auth.uid(), case when t.passenger_id = auth.uid() then t.driver_id else t.passenger_id end, t.passenger_id = auth.uid(), p_stars, left(nullif(trim(coalesce(p_comment, '')), ''), 300));
exception when unique_violation then raise exception 'Vous avez déjà noté ce trajet';
end;
$$;
create or replace function public.sec_driver_ratings(p_trips uuid[]) returns table (trip_id uuid, stars numeric, ratings int)
language sql stable security definer set search_path = public as $$
  select t.id, round(avg(r.stars), 1), count(*)::int from public.carpool_trips t join public.sec_ratings r on r.target_id = t.driver_id and r.as_driver
   where t.id = any (p_trips[1:100]) and auth.uid() is not null group by t.id
$$;
create or replace function public.sec_passenger_ratings(p_trips uuid[]) returns table (booking_id uuid, stars numeric, ratings int, rated boolean)
language sql stable security definer set search_path = public as $$
  select b.id, (select round(avg(r.stars), 1) from public.sec_ratings r where r.target_id = b.passenger_id and not r.as_driver),
         (select count(*)::int from public.sec_ratings r where r.target_id = b.passenger_id and not r.as_driver),
         exists (select 1 from public.sec_ratings r where r.booking_id = b.id and r.rater_id = auth.uid())
    from public.carpool_trips t join public.carpool_bookings b on b.trip_id = t.id where t.id = any (p_trips[1:100]) and t.driver_id = auth.uid()
$$;

-- ---------- Équipe : comptes et rôles ----------
create or replace function public.sec_users(p_query text default null)
returns table (id uuid, full_name text, email text, phone text, city text, status account_status, blocked_reason text, id_verified boolean, staff boolean, created_at timestamptz, roles jsonb, confirmed_reports int)
language plpgsql stable security definer set search_path = public as $$
declare q text := lower(trim(coalesce(p_query, '')));
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  return query
  select p.id, p.full_name, u.email::text, p.phone, p.city, p.status, p.blocked_reason, p.id_verified, p.staff_role is not null, p.created_at,
         coalesce((select jsonb_agg(jsonb_build_object('role', r.role, 'status', r.status) order by r.role) from public.profile_roles r where r.profile_id = p.id), '[]'),
         (select count(*)::int from public.sec_incidents i where i.target_id = p.id and i.status = 'confirme')
    from public.profiles p join auth.users u on u.id = p.id
   where q = '' or strpos(lower(p.full_name), q) > 0 or strpos(lower(u.email::text), q) > 0 or strpos(regexp_replace(coalesce(p.phone, ''), '[^0-9+]', '', 'g'), regexp_replace(q, '[ .-]', '', 'g')) > 0
   order by (p.status = 'bloque') desc, p.created_at desc limit 50;
end;
$$;

create or replace function public.sec_set_blocked(p_profile uuid, p_blocked boolean, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_profile = auth.uid() then raise exception 'Vous ne pouvez pas bloquer votre propre compte'; end if;
  if p_blocked and coalesce(trim(p_reason), '') = '' then raise exception 'Motif obligatoire'; end if;
  if exists (select 1 from public.profiles where id = p_profile and staff_role is not null) then raise exception 'Un membre de l''équipe ne peut pas être bloqué ici'; end if;
  update public.profiles set status = case when p_blocked then 'bloque' else 'actif' end::account_status, blocked_reason = case when p_blocked then left(trim(p_reason), 300) end
   where id = p_profile and (status = 'bloque') is distinct from p_blocked;
  if not found then raise exception 'Compte introuvable ou déjà dans cet état'; end if;
  if p_blocked then update public.vtc_drivers set online = false where profile_id = p_profile; end if;
  perform public.notif_send(p_profile, 'compte', case when p_blocked then 'Votre compte est bloqué' else 'Votre compte est débloqué' end, case when p_blocked then trim(p_reason) end, '/aide');
  perform public.log_admin(case when p_blocked then 'compte bloqué' else 'compte débloqué' end, p_profile, p_reason);
end;
$$;

-- Rôle VTC suspendu : hors ligne aussitôt. La course en cours peut se terminer.
create or replace function public.sec_on_role() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role in ('chauffeur_vtc', 'flotte_vtc') and not exists (select 1 from public.profile_roles where profile_id = new.profile_id and role in ('chauffeur_vtc', 'flotte_vtc') and status = 'actif') then
    update public.vtc_drivers set online = false where profile_id = new.profile_id;
  end if;
  return null;
end;
$$;
create trigger sec_role after update on public.profile_roles for each row when (new.status = 'suspendu' and old.status = 'actif') execute function public.sec_on_role();

-- Aucune nouvelle affaire avec un professionnel bloqué ou suspendu ; ce qui est déjà engagé va à son terme.
create or replace function public.sec_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_who uuid; v_role transvia_role;
begin
  if tg_table_name = 'carpool_bookings' then select driver_id into v_who from public.carpool_trips where id = new.trip_id; v_role := 'conducteur_covoiturage';
  elsif tg_table_name = 'bus_bookings' then select c.owner_id into v_who from public.bus_departures d join public.bus_companies c on c.id = d.company_id where d.id = new.departure_id; v_role := 'compagnie';
  elsif tg_table_name = 'bus_departures' then select owner_id into v_who from public.bus_companies where id = new.company_id; v_role := 'compagnie';
  elsif tg_table_name = 'rental_bookings' then v_who := new.owner_id; v_role := 'loueur';
  else v_who := new.driver_id; v_role := case when tg_table_name = 'vtc_rides' then 'chauffeur_vtc' else 'chauffeur_fret' end::transvia_role;
  end if;
  if exists (select 1 from public.profiles where id = v_who and status = 'bloque') or exists (select 1 from public.profile_roles where profile_id = v_who and role = v_role and status = 'suspendu') then
    if v_who = auth.uid() then raise exception 'Compte bloqué ou rôle suspendu : écrivez à l''équipe depuis la page Aide'; end if;
    raise exception 'Cette offre n''est plus disponible';
  end if;
  return new;
end;
$$;
create trigger sec_guard before insert on public.carpool_bookings for each row execute function public.sec_guard();
create trigger sec_guard_accept before update on public.carpool_bookings for each row when (new.status = 'confirmee' and old.status = 'en_attente') execute function public.sec_guard();
create trigger sec_guard before insert on public.bus_bookings for each row execute function public.sec_guard();
create trigger sec_guard before insert on public.bus_departures for each row execute function public.sec_guard();
create trigger sec_guard before insert on public.rental_bookings for each row execute function public.sec_guard();
create trigger sec_guard before update on public.vtc_rides for each row when (new.status = 'acceptee' and old.status = 'demande') execute function public.sec_guard();
create trigger sec_guard before update on public.fret_missions for each row when (new.status = 'acceptee' and old.status = 'disponible') execute function public.sec_guard();

-- ---------- Droits ----------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'sec\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('sec_trip', 'sec_guard', 'sec_on_role') then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.proname = 'sec_shared' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
do $$
declare t text;
begin
  foreach t in array array['sec_contacts', 'sec_shares', 'sec_sos', 'sec_incidents', 'sec_ratings'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;
create policy sec_contacts_select on public.sec_contacts for select to authenticated using (profile_id = (select auth.uid()));
create policy sec_shares_select on public.sec_shares for select to authenticated using (profile_id = (select auth.uid()));
create policy sec_sos_select on public.sec_sos for select to authenticated using (profile_id = (select auth.uid()) or (select public.is_moderator()));
create policy sec_incidents_select on public.sec_incidents for select to authenticated using (reporter_id = (select auth.uid()) or (select public.is_moderator()));
create policy sec_ratings_select on public.sec_ratings for select to authenticated using (rater_id = (select auth.uid()));
