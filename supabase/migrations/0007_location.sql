-- Lot 7 — Location de véhicules (particuliers, professionnels, camions).
-- Mise à disposition d'un véhicule, strictement séparée du Fret (transport de marchandises).
-- Le locataire paie location + caution par Wallet (séquestre) ; le loueur (rôle actif, annonce validée par
-- Transvia) accepte, remet le véhicule contre le code du locataire, puis confirme le retour.
-- Hypothèses à valider : commission 10 % ; annulation à moins de 24 h du départ = 50 % de la location ;
-- demande sans réponse remboursée après 24 h ; retour non contesté sous 48 h = caution rendue.
-- L'assurance optionnelle de la maquette n'est PAS vendue ici : aucun assureur n'est contractualisé.

create type rental_kind as enum ('voiture', 'utilitaire', 'camion');
create type rental_listing_status as enum ('en_validation', 'publiee', 'refusee');
create type rental_status as enum ('demandee', 'acceptee', 'en_cours', 'litige', 'terminee', 'refusee', 'annulee', 'expiree');

create table public.rental_vehicles (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  kind rental_kind not null,
  plate text not null unique,
  model text not null,
  city text not null,
  area text not null,
  description text not null default '',
  professional boolean not null default false,
  price_day_fcfa int not null check (price_day_fcfa between 5000 and 1000000),
  deposit_fcfa int not null check (deposit_fcfa between 0 and 5000000),
  self_drive boolean not null default true,                 -- proposé sans chauffeur
  driver_fee_day_fcfa int check (driver_fee_day_fcfa between 0 and 200000), -- null = pas de chauffeur proposé
  status rental_listing_status not null default 'en_validation',
  reason text,
  available boolean not null default true,
  created_at timestamptz not null default now(),
  check (self_drive or driver_fee_day_fcfa is not null)
);
create index rental_vehicles_search_idx on public.rental_vehicles (city, kind) where status = 'publiee' and available;
create index rental_vehicles_owner_idx on public.rental_vehicles (owner_id);

create table public.rental_bookings (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique,
  vehicle_id uuid not null references public.rental_vehicles(id),
  owner_id uuid not null references public.profiles(id),
  renter_id uuid not null references public.profiles(id),
  start_date date not null,
  end_date date not null,                                   -- dernier jour inclus
  with_driver boolean not null,
  license_number text,
  rental_fcfa int not null check (rental_fcfa > 0),         -- jours × (prix + chauffeur)
  deposit_fcfa int not null check (deposit_fcfa >= 0),
  handover_code text not null,
  status rental_status not null default 'demandee',
  start_km int, end_km int,
  start_note text, end_note text,
  return_declared_at timestamptz,                           -- retour déclaré par le locataire
  dispute_by uuid references public.profiles(id),
  dispute_note text,
  decision_note text,
  rental_refund_fcfa int not null default 0,
  deposit_kept_fcfa int not null default 0,
  owner_net_fcfa int not null default 0,
  commission_fcfa int not null default 0,
  owner_stars int check (owner_stars between 1 and 5),      -- note donnée au loueur / véhicule
  renter_stars int check (renter_stars between 1 and 5),    -- note donnée au locataire
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (end_date >= start_date),
  check (owner_id <> renter_id)
);
create index rental_bookings_vehicle_idx on public.rental_bookings (vehicle_id, start_date, end_date);
create index rental_bookings_renter_idx on public.rental_bookings (renter_id, created_at desc);
create index rental_bookings_owner_idx on public.rental_bookings (owner_id, created_at desc);

-- ---------- Internes ----------
create or replace function public.rental_today() returns date
language sql stable set search_path = public as $$ select (now() at time zone 'Africa/Abidjan')::date $$;

create or replace function public.rental_is_busy(p_vehicle uuid, p_start date, p_end date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.rental_bookings b where b.vehicle_id = p_vehicle
    and b.status in ('demandee', 'acceptee', 'en_cours', 'litige')
    -- un véhicule non rendu à la date prévue reste occupé jusqu'à son retour effectif
    and b.start_date <= p_end
    and (case when b.status in ('en_cours', 'litige') then greatest(b.end_date, public.rental_today()) else b.end_date end) >= p_start)
$$;

-- Clôture unique : rembourse la part de location et la caution, paie le loueur net de 10 % sur la location.
-- La caution versée au loueur est un dédommagement : aucune commission dessus.
create or replace function public.rental_settle(p_booking uuid, p_rental_refund int, p_deposit_kept int, p_status rental_status) returns void
language plpgsql security definer set search_path = public as $$
declare b public.rental_bookings; v_comm int; v_net int;
begin
  select * into b from public.rental_bookings where id = p_booking for update;
  if b.status in ('terminee', 'refusee', 'annulee', 'expiree') then raise exception 'Location déjà clôturée'; end if;
  if p_rental_refund is null or p_rental_refund < 0 or p_rental_refund > b.rental_fcfa then raise exception 'Remboursement de 0 à % FCFA', b.rental_fcfa; end if;
  if p_deposit_kept is null or p_deposit_kept < 0 or p_deposit_kept > b.deposit_fcfa then raise exception 'Part de caution de 0 à % FCFA', b.deposit_fcfa; end if;
  v_comm := round((b.rental_fcfa - p_rental_refund) * 0.10);
  v_net := b.rental_fcfa - p_rental_refund - v_comm;
  if p_rental_refund > 0 then perform public.wallet_post(b.renter_id, p_rental_refund, 'remboursement', 'Remboursement location ' || b.ref, auth.uid()); end if;
  if b.deposit_fcfa - p_deposit_kept > 0 then perform public.wallet_post(b.renter_id, b.deposit_fcfa - p_deposit_kept, 'remboursement', 'Caution rendue ' || b.ref, auth.uid()); end if;
  if v_net > 0 then perform public.wallet_post(b.owner_id, v_net, 'revenu', 'Location ' || b.ref, auth.uid()); end if;
  if p_deposit_kept > 0 then perform public.wallet_post(b.owner_id, p_deposit_kept, 'revenu', 'Dédommagement sur caution ' || b.ref, auth.uid()); end if;
  update public.rental_bookings set status = p_status, rental_refund_fcfa = p_rental_refund, deposit_kept_fcfa = p_deposit_kept,
    owner_net_fcfa = v_net, commission_fcfa = v_comm, updated_at = now() where id = p_booking;
end;
$$;

-- Échéances : demande sans réponse, remise jamais faite, retour déclaré et non contesté.
create or replace function public.rental_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  for r in select id, status, rental_fcfa from public.rental_bookings
    where (status = 'demandee' and (created_at < now() - interval '24 hours' or start_date < public.rental_today()))
       or (status = 'acceptee' and end_date < public.rental_today())
       or (status = 'en_cours' and return_declared_at < now() - interval '48 hours')
    order by id for update skip locked loop
    if r.status = 'demandee' then perform public.rental_settle(r.id, r.rental_fcfa, 0, 'expiree');
    elsif r.status = 'en_cours' then perform public.rental_settle(r.id, 0, 0, 'terminee');
    else update public.rental_bookings set status = 'litige', updated_at = now(),
           dispute_note = 'Automatique : le véhicule n''a jamais été remis pendant la période réservée' where id = r.id;
    end if;
    n := n + 1;
  end loop;
  return n;
end;
$$;

create or replace function public.rental_require_owner() returns uuid
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id
                 where r.profile_id = auth.uid() and r.role = 'loueur' and r.status = 'actif' and p.status = 'actif') then
    raise exception 'Rôle Loueur non activé : demandez-le depuis Mon compte';
  end if;
  return auth.uid();
end;
$$;

-- ---------- Loueur : annonces ----------
-- Une annonce refusée peut être corrigée et renvoyée avec la même plaque.
create or replace function public.rental_add_vehicle(
  p_kind rental_kind, p_plate text, p_model text, p_city text, p_area text, p_description text, p_professional boolean,
  p_price_day int, p_deposit int, p_self_drive boolean, p_driver_fee int
) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.rental_require_owner(); v_id uuid; v_plate text := upper(regexp_replace(trim(coalesce(p_plate, '')), '\s+', ' ', 'g'));
begin
  if v_plate = '' or coalesce(trim(p_model), '') = '' or coalesce(trim(p_area), '') = '' then raise exception 'Plaque, modèle et quartier obligatoires'; end if;
  if not exists (select 1 from public.carpool_routes where p_city in (city_a, city_b)) then raise exception 'Ville non desservie'; end if;
  if p_price_day is null or p_price_day not between 5000 and 1000000 then raise exception 'Prix par jour de 5 000 à 1 000 000 FCFA'; end if;
  if p_deposit is null or p_deposit not between 0 and 5000000 then raise exception 'Caution de 0 à 5 000 000 FCFA'; end if;
  if p_driver_fee is not null and p_driver_fee not between 0 and 200000 then raise exception 'Supplément chauffeur de 0 à 200 000 FCFA'; end if;
  if not coalesce(p_self_drive, false) and p_driver_fee is null then raise exception 'Choisissez au moins un mode : sans chauffeur ou avec chauffeur'; end if;
  insert into public.rental_vehicles as v (owner_id, kind, plate, model, city, area, description, professional, price_day_fcfa, deposit_fcfa, self_drive, driver_fee_day_fcfa)
  values (v_uid, p_kind, v_plate, trim(p_model), p_city, trim(p_area), trim(coalesce(p_description, '')), coalesce(p_professional, false),
          p_price_day, p_deposit, coalesce(p_self_drive, false), p_driver_fee)
  on conflict (plate) do update set kind = excluded.kind, model = excluded.model, city = excluded.city, area = excluded.area,
    description = excluded.description, professional = excluded.professional, price_day_fcfa = excluded.price_day_fcfa,
    deposit_fcfa = excluded.deposit_fcfa, self_drive = excluded.self_drive, driver_fee_day_fcfa = excluded.driver_fee_day_fcfa,
    status = 'en_validation', reason = null
    where v.owner_id = v_uid and v.status = 'refusee'
  returning v.id into v_id;
  if v_id is null then raise exception 'Cette plaque est déjà enregistrée'; end if;
  return v_id;
end;
$$;

create or replace function public.rental_update_vehicle(p_vehicle uuid, p_price_day int, p_deposit int, p_available boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_price_day is null or p_price_day not between 5000 and 1000000 then raise exception 'Prix par jour de 5 000 à 1 000 000 FCFA'; end if;
  if p_deposit is null or p_deposit not between 0 and 5000000 then raise exception 'Caution de 0 à 5 000 000 FCFA'; end if;
  update public.rental_vehicles set price_day_fcfa = p_price_day, deposit_fcfa = p_deposit, available = coalesce(p_available, false)
   where id = p_vehicle and owner_id = auth.uid();
  if not found then raise exception 'Véhicule introuvable'; end if;
end;
$$;

create or replace function public.rental_decide_vehicle(p_vehicle uuid, p_accept boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_owner uuid;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_accept is null then raise exception 'Décision invalide'; end if;
  if not p_accept and coalesce(trim(p_reason), '') = '' then raise exception 'Motif obligatoire pour un refus'; end if;
  update public.rental_vehicles set status = case when p_accept then 'publiee' else 'refusee' end::rental_listing_status,
         reason = case when p_accept then null else trim(p_reason) end where id = p_vehicle returning owner_id into v_owner;
  if not found then raise exception 'Annonce introuvable'; end if;
  perform public.log_admin('location annonce ' || case when p_accept then 'publiée' else 'refusée' end, v_owner, coalesce(p_reason, p_vehicle::text));
end;
$$;

-- ---------- Locataire ----------
create or replace function public.rental_search(p_city text, p_start date, p_end date, p_kind rental_kind default null, p_with_driver boolean default false)
returns table (id uuid, kind rental_kind, model text, area text, description text, professional boolean, mine boolean,
               price_day_fcfa int, driver_fee_day_fcfa int, days int, rental_fcfa int, deposit_fcfa int, stars numeric, ratings bigint)
language plpgsql security definer set search_path = public as $$
declare v_days int := p_end - p_start + 1;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_start is null or p_end is null or p_start < public.rental_today() or p_end < p_start then raise exception 'Dates invalides'; end if;
  if v_days > 30 then raise exception 'Location de 30 jours maximum'; end if;
  perform public.rental_sweep();
  return query
  select v.id, v.kind, v.model, v.area, v.description, v.professional, v.owner_id = auth.uid(), v.price_day_fcfa, v.driver_fee_day_fcfa, v_days,
         v_days * (v.price_day_fcfa + case when p_with_driver then v.driver_fee_day_fcfa else 0 end),
         case when p_with_driver then 0 else v.deposit_fcfa end, s.a, s.c
  from public.rental_vehicles v
  cross join lateral (select round(avg(b.owner_stars), 1) a, count(b.owner_stars) c from public.rental_bookings b where b.vehicle_id = v.id) s
  where v.status = 'publiee' and v.available and v.city = p_city and (p_kind is null or v.kind = p_kind)
    and (case when p_with_driver then v.driver_fee_day_fcfa is not null else v.self_drive end)
    and exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id
                where r.profile_id = v.owner_id and r.role = 'loueur' and r.status = 'actif' and p.status = 'actif')
    and not public.rental_is_busy(v.id, p_start, p_end)
  order by v.price_day_fcfa, v.created_at limit 50;
end;
$$;

-- p_expected : total affiché au locataire ; si le loueur a changé son prix entre-temps, rien n'est débité.
create or replace function public.rental_request(p_vehicle uuid, p_start date, p_end date, p_with_driver boolean,
  p_license text, p_license_ok boolean, p_expected int) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v public.rental_vehicles; v_days int; v_rental int; v_dep int; v_bal bigint; v_ref text; v_id uuid; v_drv boolean := coalesce(p_with_driver, false);
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and id_verified) then raise exception 'Identité à vérifier : envoyez votre pièce depuis Mon compte avant de louer'; end if;
  if p_start is null or p_end is null or p_start < public.rental_today() or p_end < p_start then raise exception 'Dates invalides'; end if;
  v_days := p_end - p_start + 1;
  if v_days > 30 then raise exception 'Location de 30 jours maximum'; end if;
  if p_start > public.rental_today() + 180 then raise exception 'Réservation 6 mois à l''avance maximum'; end if;
  perform public.rental_sweep();
  -- le verrou sur le véhicule empêche deux réservations simultanées des mêmes dates
  select * into v from public.rental_vehicles where id = p_vehicle for update;
  if not found or v.status <> 'publiee' or not v.available
     or not exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id
                    where r.profile_id = v.owner_id and r.role = 'loueur' and r.status = 'actif' and p.status = 'actif') then
    raise exception 'Véhicule indisponible';
  end if;
  if v.owner_id = v_uid then raise exception 'Vous ne pouvez pas louer votre propre véhicule'; end if;
  if v_drv and v.driver_fee_day_fcfa is null then raise exception 'Ce véhicule est proposé sans chauffeur uniquement'; end if;
  if not v_drv then
    if not v.self_drive then raise exception 'Ce véhicule est proposé avec chauffeur uniquement'; end if;
    if length(trim(coalesce(p_license, ''))) < 5 or not coalesce(p_license_ok, false) then
      raise exception 'Numéro de permis et certification obligatoires%', case when v.kind = 'camion' then ' (permis C pour un camion)' else '' end;
    end if;
  end if;
  if public.rental_is_busy(p_vehicle, p_start, p_end) then raise exception 'Véhicule déjà réservé sur ces dates'; end if;
  v_rental := v_days * (v.price_day_fcfa + case when v_drv then v.driver_fee_day_fcfa else 0 end);
  v_dep := case when v_drv then 0 else v.deposit_fcfa end;
  if p_expected is distinct from v_rental + v_dep then raise exception 'Le tarif a changé : relancez la recherche'; end if;
  select balance_fcfa into v_bal from public.wallets where profile_id = v_uid;
  if v_bal is null or v_bal < v_rental + v_dep then raise exception 'Solde Wallet insuffisant : il faut % FCFA (caution comprise)', v_rental + v_dep; end if;
  v_ref := 'TVL-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  perform public.wallet_post(v_uid, -v_rental, 'paiement', 'Location ' || v.model || ' (' || v_ref || ')', v_uid);
  if v_dep > 0 then perform public.wallet_post(v_uid, -v_dep, 'paiement', 'Caution bloquée ' || v_ref, v_uid); end if;
  insert into public.rental_bookings (ref, vehicle_id, owner_id, renter_id, start_date, end_date, with_driver, license_number, rental_fcfa, deposit_fcfa, handover_code)
  values (v_ref, p_vehicle, v.owner_id, v_uid, p_start, p_end, v_drv, case when v_drv then null else trim(p_license) end, v_rental, v_dep,
          lpad((floor(random() * 1000000))::int::text, 6, '0')) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.rental_my_code(p_booking uuid) returns text
language sql stable security definer set search_path = public as $$
  select handover_code from public.rental_bookings where id = p_booking and renter_id = auth.uid() and status = 'acceptee'
$$;

-- Coordonnées de l'autre partie : seulement une fois la demande acceptée et tant que la location est ouverte.
create or replace function public.rental_contact(p_booking uuid) returns table (full_name text, phone text)
language sql stable security definer set search_path = public as $$
  select p.full_name, p.phone from public.rental_bookings b
  join public.profiles p on p.id = case when b.renter_id = auth.uid() then b.owner_id else b.renter_id end
  where b.id = p_booking and auth.uid() in (b.renter_id, b.owner_id) and b.status in ('acceptee', 'en_cours', 'litige')
$$;

create or replace function public.rental_cancel(p_booking uuid) returns int
language plpgsql security definer set search_path = public as $$
declare b public.rental_bookings; v_refund int;
begin
  select * into b from public.rental_bookings where id = p_booking and auth.uid() in (renter_id, owner_id) for update;
  if not found or b.status not in ('demandee', 'acceptee') then raise exception 'Location introuvable ou déjà commencée'; end if;
  -- le loueur qui annule, une demande non acceptée ou un délai d'au moins 24 h : remboursement intégral
  v_refund := case when b.owner_id = auth.uid() or b.status = 'demandee' or (b.start_date::timestamp at time zone 'Africa/Abidjan') - now() >= interval '24 hours'
                   then b.rental_fcfa else b.rental_fcfa - round(b.rental_fcfa * 0.5)::int end;
  perform public.rental_settle(p_booking, v_refund, 0, case when b.owner_id = auth.uid() and b.status = 'demandee' then 'refusee' else 'annulee' end::rental_status);
  return v_refund + b.deposit_fcfa;
end;
$$;

create or replace function public.rental_declare_return(p_booking uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.rental_bookings set return_declared_at = now(), updated_at = now()
   where id = p_booking and renter_id = auth.uid() and status = 'en_cours' and return_declared_at is null;
  if not found then raise exception 'Location introuvable, pas en cours ou retour déjà déclaré'; end if;
end;
$$;

-- ---------- Loueur : cycle de location ----------
create or replace function public.rental_accept(p_booking uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.rental_require_owner();
begin
  update public.rental_bookings set status = 'acceptee', updated_at = now()
   where id = p_booking and owner_id = v_uid and status = 'demandee' and start_date >= public.rental_today() and created_at >= now() - interval '24 hours';
  if not found then raise exception 'Demande introuvable, déjà traitée ou expirée'; end if;
end;
$$;

create or replace function public.rental_handover(p_booking uuid, p_code text, p_km int, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare b public.rental_bookings;
begin
  select * into b from public.rental_bookings where id = p_booking and owner_id = auth.uid() for update;
  if not found or b.status <> 'acceptee' then raise exception 'Location introuvable ou pas à cette étape'; end if;
  if public.rental_today() < b.start_date then raise exception 'Remise possible à partir du %', to_char(b.start_date, 'DD/MM/YYYY'); end if;
  if public.rental_today() > b.end_date then raise exception 'Période de location dépassée'; end if;
  if p_km is null or p_km < 0 then raise exception 'Kilométrage obligatoire'; end if;
  if b.handover_code <> trim(coalesce(p_code, '')) then raise exception 'Code de remise incorrect : demandez-le au locataire'; end if;
  update public.rental_bookings set status = 'en_cours', start_km = p_km, start_note = nullif(trim(coalesce(p_note, '')), ''), updated_at = now() where id = p_booking;
end;
$$;

create or replace function public.rental_confirm_return(p_booking uuid, p_km int, p_note text) returns int
language plpgsql security definer set search_path = public as $$
declare b public.rental_bookings;
begin
  select * into b from public.rental_bookings where id = p_booking and owner_id = auth.uid() for update;
  if not found or b.status <> 'en_cours' then raise exception 'Location introuvable ou pas en cours'; end if;
  if p_km is null or p_km < b.start_km then raise exception 'Kilométrage de retour inférieur au départ (% km)', b.start_km; end if;
  update public.rental_bookings set end_km = p_km, end_note = nullif(trim(coalesce(p_note, '')), '') where id = p_booking;
  perform public.rental_settle(p_booking, 0, 0, 'terminee');
  return (select owner_net_fcfa from public.rental_bookings where id = p_booking);
end;
$$;

-- Dommage, véhicule non rendu, panne… : loueur ou locataire. Location et caution restent gelées jusqu'à la décision.
create or replace function public.rental_dispute(p_booking uuid, p_note text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if length(trim(coalesce(p_note, ''))) < 5 then raise exception 'Décrivez le problème'; end if;
  update public.rental_bookings set status = 'litige', dispute_by = auth.uid(), dispute_note = trim(p_note), updated_at = now()
   where id = p_booking and auth.uid() in (owner_id, renter_id) and status = 'en_cours';
  if not found then raise exception 'Location introuvable ou pas en cours'; end if;
end;
$$;

create or replace function public.rental_decide_dispute(p_booking uuid, p_rental_refund int, p_deposit_kept int, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare b public.rental_bookings;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'Motif obligatoire'; end if;
  select * into b from public.rental_bookings where id = p_booking for update;
  if not found or b.status <> 'litige' then raise exception 'Aucun litige ouvert sur cette location'; end if;
  if auth.uid() in (b.owner_id, b.renter_id) then raise exception 'Vous êtes partie à ce litige : un autre membre de l''équipe doit trancher'; end if;
  perform public.rental_settle(p_booking, p_rental_refund, p_deposit_kept, 'terminee');
  update public.rental_bookings set decision_note = trim(p_note) where id = p_booking;
  perform public.log_admin('location litige ' || b.ref || ' : ' || p_rental_refund || ' remboursés, ' || p_deposit_kept || ' de caution au loueur', b.renter_id, p_note);
end;
$$;

create or replace function public.rental_rate(p_booking uuid, p_stars int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_stars is null or p_stars not between 1 and 5 then raise exception 'Note de 1 à 5'; end if;
  update public.rental_bookings set
    owner_stars = case when renter_id = auth.uid() then p_stars else owner_stars end,
    renter_stars = case when owner_id = auth.uid() then p_stars else renter_stars end
   where id = p_booking and status = 'terminee'
     and ((renter_id = auth.uid() and owner_stars is null) or (owner_id = auth.uid() and renter_stars is null));
  if not found then raise exception 'Location non terminée ou déjà notée'; end if;
end;
$$;

-- ---------- Droits ----------
-- Uniquement sur les fonctions de ce lot : ne plus faire de « revoke … on all functions », qui retirait
-- aux visiteurs les droits accordés par les lots précédents.
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'rental\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('rental_settle', 'rental_is_busy', 'rental_today', 'rental_require_owner') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;

-- Correctif : le Lot 6 avait retiré le suivi public des colis (/suivi sans compte).
grant execute on function public.colis_track(text) to anon;

alter table public.rental_vehicles enable row level security;
alter table public.rental_bookings enable row level security;
create policy rental_bookings_select on public.rental_bookings for select to authenticated
  using (renter_id = (select auth.uid()) or owner_id = (select auth.uid()) or (select public.is_staff()));
create policy rental_vehicles_select on public.rental_vehicles for select to authenticated
  using (owner_id = (select auth.uid()) or (select public.is_staff())
         or exists (select 1 from public.rental_bookings b where b.vehicle_id = rental_vehicles.id and b.renter_id = (select auth.uid())));

revoke all on public.rental_vehicles, public.rental_bookings from anon, authenticated;
grant select on public.rental_vehicles to authenticated;
-- tout sauf handover_code
grant select (id, ref, vehicle_id, owner_id, renter_id, start_date, end_date, with_driver, license_number, rental_fcfa, deposit_fcfa, status,
              start_km, end_km, start_note, end_note, return_declared_at, dispute_by, dispute_note, decision_note, rental_refund_fcfa,
              deposit_kept_fcfa, owner_net_fcfa, commission_fcfa, owner_stars, renter_stars, created_at, updated_at)
  on public.rental_bookings to authenticated;
