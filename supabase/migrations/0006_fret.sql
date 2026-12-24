-- Lot 6 — Fret : transport de marchandises (500 kg et plus), strictement séparé de Colis.
-- Le client publie une demande payée par Wallet (séquestre) ; un chauffeur indépendant au rôle
-- « chauffeur_fret », avec un camion approuvé par Transvia, l'accepte, enlève, puis livre contre le code du destinataire.
-- Hypothèses à valider : 20 000 + 60 FCFA/km + 9 000 FCFA/tonne × coefficient du type de camion, arrondi à 500 ;
-- commission 8 % ; annulation client après acceptation = 10 % de frais ; tolérance de poids à l'enlèvement +15 %.

create type fret_truck_type as enum ('plateau', 'semi', 'citerne', 'grue', 'curage', 'porte_char');
create type fret_cargo_type as enum ('denrees', 'btp', 'generales', 'vehicules');
create type fret_status as enum ('disponible', 'acceptee', 'en_cours', 'livree', 'annulee');

create table public.fret_trucks (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  plate text not null unique,
  model text not null,
  truck_type fret_truck_type not null,
  volume_m3 numeric(6,1) not null check (volume_m3 > 0 and volume_m3 <= 200),
  payload_kg int not null check (payload_kg between 500 and 60000),
  approved boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.fret_missions (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique,
  shipper_id uuid not null references public.profiles(id),
  driver_id uuid references public.profiles(id),
  truck_id uuid references public.fret_trucks(id),
  origin text not null,
  destination text not null,
  pickup_address text not null check (length(trim(pickup_address)) >= 3),
  delivery_address text not null check (length(trim(delivery_address)) >= 3),
  pickup_date date not null,
  cargo_type fret_cargo_type not null,
  truck_type fret_truck_type not null,
  description text not null check (length(trim(description)) >= 3),
  weight_kg int not null check (weight_kg >= 500),
  measured_weight_kg int,
  volume_m3 numeric(6,1) not null check (volume_m3 > 0),
  recipient_name text not null check (length(trim(recipient_name)) >= 2),
  recipient_phone text not null,
  km int not null,
  price_fcfa int not null check (price_fcfa > 0),
  otp text not null,
  status fret_status not null default 'disponible',
  refunded_fcfa int not null default 0,
  driver_net_fcfa int not null default 0,
  commission_fcfa int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (origin <> destination)
);
create index fret_open_idx on public.fret_missions (truck_type, pickup_date) where status = 'disponible';
create index fret_shipper_idx on public.fret_missions (shipper_id, created_at desc);
create index fret_driver_idx on public.fret_missions (driver_id, created_at desc);

create table public.fret_events (
  id bigint generated always as identity primary key,
  mission_id uuid not null references public.fret_missions(id),
  status fret_status not null,
  actor_id uuid references public.profiles(id),
  note text,
  at timestamptz not null default now()
);
create index fret_events_idx on public.fret_events (mission_id, at);

-- ---------- Internes ----------
create or replace function public.fret_price(p_km int, p_weight_kg int, p_type fret_truck_type) returns int
language sql immutable set search_path = public as $$
  select (round((20000 + 60 * p_km + 9000 * (p_weight_kg / 1000.0)) *
    case p_type when 'plateau' then 1 when 'semi' then 1.2 when 'citerne' then 1.3 when 'grue' then 1.5
                when 'curage' then 1.4 else 1.6 end / 500) * 500)::int
$$;

create or replace function public.fret_event(p_mission uuid, p_status fret_status, p_actor uuid, p_note text) returns void
language sql security definer set search_path = public as $$
  insert into public.fret_events (mission_id, status, actor_id, note) values (p_mission, p_status, p_actor, p_note)
$$;

create or replace function public.fret_settle(p_mission uuid, p_refund int, p_status fret_status, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v_ret int; v_comm int := 0; v_net int := 0;
begin
  select * into m from public.fret_missions where id = p_mission for update;
  if p_refund > 0 then
    perform public.wallet_post(m.shipper_id, p_refund, 'remboursement', 'Remboursement fret ' || m.ref, auth.uid());
  end if;
  v_ret := m.price_fcfa - p_refund;
  if v_ret > 0 and m.driver_id is not null then
    v_comm := round(v_ret * 0.08);
    v_net := v_ret - v_comm;
    perform public.wallet_post(m.driver_id, v_net, 'revenu', 'Fret ' || m.ref, auth.uid());
  elsif v_ret > 0 then
    perform public.wallet_post(m.shipper_id, v_ret, 'remboursement', 'Remboursement fret ' || m.ref, auth.uid());
    p_refund := m.price_fcfa;
  end if;
  update public.fret_missions set status = p_status, refunded_fcfa = p_refund, driver_net_fcfa = v_net,
    commission_fcfa = v_comm, updated_at = now() where id = p_mission;
  perform public.fret_event(p_mission, p_status, auth.uid(), p_note);
end;
$$;
revoke all on function public.fret_price(int, int, fret_truck_type), public.fret_event(uuid, fret_status, uuid, text),
  public.fret_settle(uuid, int, fret_status, text) from public, anon, authenticated;

-- demandes sans chauffeur dont la date d'enlèvement est passée : remboursement intégral
create or replace function public.fret_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  for r in select id, price_fcfa from public.fret_missions
           where status = 'disponible' and pickup_date < (now() at time zone 'Africa/Abidjan')::date for update skip locked loop
    perform public.fret_settle(r.id, r.price_fcfa, 'annulee', 'Aucun chauffeur avant la date d''enlèvement : remboursé');
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- ---------- Camions et chauffeurs ----------
create or replace function public.fret_add_truck(p_plate text, p_model text, p_type fret_truck_type, p_volume numeric, p_payload int) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_id uuid;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profile_roles where profile_id = v_uid and role = 'chauffeur_fret' and status = 'actif') then
    raise exception 'Rôle Chauffeur Fret non activé : demandez-le depuis Mon compte';
  end if;
  if coalesce(trim(p_plate), '') = '' or coalesce(trim(p_model), '') = '' then raise exception 'Plaque et modèle obligatoires'; end if;
  insert into public.fret_trucks (owner_id, plate, model, truck_type, volume_m3, payload_kg)
  values (v_uid, upper(trim(p_plate)), trim(p_model), p_type, p_volume, p_payload) returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Cette plaque est déjà enregistrée';
end;
$$;

create or replace function public.fret_approve_truck(p_truck uuid, p_approved boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  update public.fret_trucks set approved = p_approved where id = p_truck;
  if not found then raise exception 'Camion introuvable'; end if;
  perform public.log_admin('fret camion ' || case when p_approved then 'approuvé' else 'approbation retirée' end, null, p_truck::text);
end;
$$;

-- ---------- Client expéditeur ----------
create or replace function public.fret_quote(p_origin text, p_destination text, p_weight int, p_type fret_truck_type)
returns table (km int, price_fcfa int)
language plpgsql stable security definer set search_path = public as $$
declare v_km int;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  v_km := public.carpool_distance(p_origin, p_destination);
  if v_km is null then raise exception 'Liaison non disponible'; end if;
  if p_weight is null or p_weight < 500 then raise exception 'Fret à partir de 500 kg (jusqu''à 30 kg : Transvia Colis)'; end if;
  return query select v_km, public.fret_price(v_km, p_weight, p_type);
end;
$$;

create or replace function public.fret_create(
  p_origin text, p_destination text, p_pickup_address text, p_delivery_address text, p_pickup_date date,
  p_cargo fret_cargo_type, p_truck_type fret_truck_type, p_description text, p_weight int, p_volume numeric,
  p_recipient_name text, p_recipient_phone text
) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_km int; v_price int; v_phone text; v_ref text; v_otp text; v_id uuid; v_bal bigint;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  perform public.fret_sweep();
  v_km := public.carpool_distance(p_origin, p_destination);
  if v_km is null then raise exception 'Liaison non disponible'; end if;
  if p_weight is null or p_weight < 500 then raise exception 'Fret à partir de 500 kg (jusqu''à 30 kg : Transvia Colis)'; end if;
  if p_volume is null or p_volume <= 0 or p_volume > 200 then raise exception 'Volume de 0,1 à 200 m³'; end if;
  if p_pickup_date is null or p_pickup_date < (now() at time zone 'Africa/Abidjan')::date then raise exception 'Date d''enlèvement passée'; end if;
  v_phone := regexp_replace(coalesce(p_recipient_phone, ''), '[ .-]', '', 'g');
  if v_phone !~ '^(\+225|00225)?[0-9]{10}$' then raise exception 'Téléphone du destinataire invalide (10 chiffres)'; end if;
  v_price := public.fret_price(v_km, p_weight, p_truck_type);
  select balance_fcfa into v_bal from public.wallets where profile_id = v_uid;
  if v_bal is null or v_bal < v_price then raise exception 'Solde Wallet insuffisant : il faut % FCFA', v_price; end if;
  v_ref := 'TVF-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
  v_otp := lpad((floor(random() * 1000000))::int::text, 6, '0');
  perform public.wallet_post(v_uid, -v_price, 'paiement', 'Fret ' || p_origin || ' → ' || p_destination || ' (' || v_ref || ')', v_uid);
  insert into public.fret_missions (ref, shipper_id, origin, destination, pickup_address, delivery_address, pickup_date, cargo_type,
    truck_type, description, weight_kg, volume_m3, recipient_name, recipient_phone, km, price_fcfa, otp)
  values (v_ref, v_uid, p_origin, p_destination, trim(p_pickup_address), trim(p_delivery_address), p_pickup_date, p_cargo,
    p_truck_type, trim(p_description), p_weight, p_volume, trim(p_recipient_name), v_phone, v_km, v_price, v_otp) returning id into v_id;
  perform public.fret_event(v_id, 'disponible', v_uid, 'Demande publiée et payée : en attente d''un chauffeur');
  return v_id;
end;
$$;

create or replace function public.fret_my_otp(p_mission uuid) returns text
language sql stable security definer set search_path = public as $$
  select otp from public.fret_missions where id = p_mission and shipper_id = auth.uid() and status in ('disponible', 'acceptee', 'en_cours')
$$;

create or replace function public.fret_cancel(p_mission uuid) returns int
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v_refund int;
begin
  select * into m from public.fret_missions where id = p_mission for update;
  if not found or m.shipper_id is distinct from auth.uid() then raise exception 'Mission introuvable'; end if;
  if m.status not in ('disponible', 'acceptee') then raise exception 'La marchandise est déjà en route : annulation impossible'; end if;
  v_refund := case m.status when 'disponible' then m.price_fcfa else m.price_fcfa - round(m.price_fcfa * 0.10)::int end;
  perform public.fret_settle(p_mission, v_refund, 'annulee', case m.status when 'disponible' then 'Annulé par le client : remboursé' else 'Annulé par le client après acceptation : frais de 10 %' end);
  return v_refund;
end;
$$;

-- ---------- Chauffeur indépendant ----------
create or replace function public.fret_open_missions()
returns table (id uuid, ref text, origin text, destination text, pickup_address text, delivery_address text, pickup_date date,
               cargo_type fret_cargo_type, truck_type fret_truck_type, description text, weight_kg int, volume_m3 numeric, km int, price_fcfa int)
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  perform public.fret_sweep();
  return query
  select m.id, m.ref, m.origin, m.destination, m.pickup_address, m.delivery_address, m.pickup_date, m.cargo_type, m.truck_type,
         m.description, m.weight_kg, m.volume_m3, m.km, m.price_fcfa
  from public.fret_missions m
  where m.status = 'disponible' and exists (select 1 from public.fret_trucks t
          where t.owner_id = auth.uid() and t.approved and t.truck_type = m.truck_type)
  order by m.pickup_date, m.created_at limit 30;
end;
$$;

create or replace function public.fret_accept(p_mission uuid, p_truck uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); m public.fret_missions; t public.fret_trucks; v_vol numeric; v_kg bigint; v_other int;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profile_roles where profile_id = v_uid and role = 'chauffeur_fret' and status = 'actif') then
    raise exception 'Rôle Chauffeur Fret non activé';
  end if;
  select * into t from public.fret_trucks where id = p_truck and owner_id = v_uid and approved;
  if not found then raise exception 'Camion introuvable ou non approuvé par Transvia'; end if;
  select * into m from public.fret_missions where id = p_mission for update;
  if not found or m.status <> 'disponible' then raise exception 'Mission déjà prise ou annulée'; end if;
  if m.truck_type <> t.truck_type then raise exception 'Type de camion incompatible avec cette mission'; end if;
  select coalesce(sum(volume_m3), 0), coalesce(sum(weight_kg), 0), count(*) filter (where origin <> m.origin or destination <> m.destination)
    into v_vol, v_kg, v_other
    from public.fret_missions where truck_id = p_truck and status in ('acceptee', 'en_cours');
  if v_other > 0 then raise exception 'Ce camion est déjà engagé sur un autre trajet'; end if;
  if v_vol + m.volume_m3 > t.volume_m3 then raise exception 'Volume insuffisant : il reste % m³', t.volume_m3 - v_vol; end if;
  if v_kg + m.weight_kg > t.payload_kg then raise exception 'Charge utile insuffisante : il reste % kg', t.payload_kg - v_kg; end if;
  update public.fret_missions set driver_id = v_uid, truck_id = p_truck, status = 'acceptee', updated_at = now() where id = p_mission;
  perform public.fret_event(p_mission, 'acceptee', v_uid, 'Mission acceptée par un chauffeur');
end;
$$;

create or replace function public.fret_driver_cancel(p_mission uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions;
begin
  select * into m from public.fret_missions where id = p_mission and driver_id = auth.uid() for update;
  if not found or m.status <> 'acceptee' then raise exception 'Mission introuvable ou déjà en route'; end if;
  update public.fret_missions set driver_id = null, truck_id = null, status = 'disponible', updated_at = now() where id = p_mission;
  perform public.fret_event(p_mission, 'disponible', auth.uid(), 'Le chauffeur s''est désisté : la mission est de nouveau disponible');
end;
$$;

create or replace function public.fret_start(p_mission uuid, p_measured_kg int) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; t public.fret_trucks;
begin
  select * into m from public.fret_missions where id = p_mission and driver_id = auth.uid() for update;
  if not found or m.status <> 'acceptee' then raise exception 'Mission introuvable ou pas à cette étape'; end if;
  select * into t from public.fret_trucks where id = m.truck_id;
  if p_measured_kg is null or p_measured_kg <= 0 then raise exception 'Poids constaté obligatoire'; end if;
  if p_measured_kg > t.payload_kg then raise exception 'Surcharge : la charge utile du camion est de % kg', t.payload_kg; end if;
  if p_measured_kg > m.weight_kg * 1.15 then
    raise exception 'Poids constaté supérieur de plus de 15 %% au poids déclaré (% kg) : enlèvement refusé', m.weight_kg;
  end if;
  update public.fret_missions set status = 'en_cours', measured_weight_kg = p_measured_kg, updated_at = now() where id = p_mission;
  perform public.fret_event(p_mission, 'en_cours', auth.uid(), 'Marchandise enlevée et pesée (' || p_measured_kg || ' kg) : en route');
end;
$$;

create or replace function public.fret_deliver(p_mission uuid, p_otp text) returns int
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions;
begin
  select * into m from public.fret_missions where id = p_mission and driver_id = auth.uid() for update;
  if not found or m.status <> 'en_cours' then raise exception 'Mission introuvable ou pas en cours'; end if;
  if m.otp <> trim(coalesce(p_otp, '')) then raise exception 'Code de livraison incorrect : demandez-le au destinataire'; end if;
  perform public.fret_settle(p_mission, 0, 'livree', 'Livré au destinataire contre son code');
  return (select driver_net_fcfa from public.fret_missions where id = p_mission);
end;
$$;

create or replace function public.fret_track(p_ref text)
returns table (ref text, status fret_status, origin text, destination text, pickup_date date,
               event_status fret_status, event_note text, event_at timestamptz)
language sql stable security definer set search_path = public as $$
  select m.ref, m.status, m.origin, m.destination, m.pickup_date, e.status, e.note, e.at
  from public.fret_missions m join public.fret_events e on e.mission_id = m.id
  where m.ref = upper(trim(p_ref)) order by e.at, e.id
$$;

-- ---------- Droits ----------
revoke execute on all functions in schema public from public, anon;
grant execute on function
  public.fret_sweep(), public.fret_add_truck(text, text, fret_truck_type, numeric, int), public.fret_approve_truck(uuid, boolean),
  public.fret_quote(text, text, int, fret_truck_type),
  public.fret_create(text, text, text, text, date, fret_cargo_type, fret_truck_type, text, int, numeric, text, text),
  public.fret_my_otp(uuid), public.fret_cancel(uuid), public.fret_open_missions(), public.fret_accept(uuid, uuid),
  public.fret_driver_cancel(uuid), public.fret_start(uuid, int), public.fret_deliver(uuid, text)
  to authenticated;
grant execute on function public.fret_track(text) to anon, authenticated;

alter table public.fret_trucks enable row level security;
alter table public.fret_missions enable row level security;
alter table public.fret_events enable row level security;
create policy fret_trucks_select on public.fret_trucks for select to authenticated using (owner_id = auth.uid() or public.is_staff());
create policy fret_missions_select on public.fret_missions for select to authenticated
  using (shipper_id = auth.uid() or driver_id = auth.uid() or public.is_staff());
create policy fret_events_select on public.fret_events for select to authenticated
  using (exists (select 1 from public.fret_missions m where m.id = mission_id and (m.shipper_id = auth.uid() or m.driver_id = auth.uid() or public.is_staff())));

revoke select on public.fret_missions from authenticated;
grant select (id, ref, shipper_id, driver_id, truck_id, origin, destination, pickup_address, delivery_address, pickup_date, cargo_type,
              truck_type, description, weight_kg, measured_weight_kg, volume_m3, recipient_name, recipient_phone, km, price_fcfa, status,
              refunded_fcfa, driver_net_fcfa, commission_fcfa, created_at, updated_at) on public.fret_missions to authenticated;
revoke all on public.fret_trucks, public.fret_missions, public.fret_events from anon;
revoke insert, update, delete on public.fret_trucks, public.fret_missions, public.fret_events from authenticated;
