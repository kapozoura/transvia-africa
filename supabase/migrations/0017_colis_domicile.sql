-- Lot 16 (2/2) — Colis à domicile : collecte et livraison par coursier, points relais, espace gare, photos.
-- Hypothèses à valider : domicile 1 000 / 1 500 / 2 500 FCFA et relais 700 / 1 000 / 1 500 FCFA selon le gabarit, par trajet ;
-- 200 FCFA au point relais, 12 % à Transvia, le reste au coursier ; créneaux de 2 h ; deux passages puis retour en gare ;
-- moto 25 kg, camionnette 500 kg ; annulation après acceptation du coursier : moitié du prix de la collecte.

insert into public.role_catalog (role, label, required_docs, sort_order) values
  ('coursier', 'Coursier (moto ou camionnette)', array['Permis de conduire','Carte grise','Assurance'], 8),
  ('point_relais', 'Point relais', array['Registre de commerce'], 9);

-- ========================= STRUCTURE =========================
create table public.colis_couriers (
  profile_id uuid primary key references public.profiles(id),
  city text not null,
  zone text not null,
  vehicle text not null check (vehicle in ('moto', 'camionnette')),
  plate text not null,
  online boolean not null default false,
  updated_at timestamptz not null default now()
);
create table public.colis_relays (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references public.profiles(id),
  name text not null,
  city text not null,
  zone text not null,
  address text not null,
  hours text not null,
  phone text not null,
  status text not null default 'en_validation' check (status in ('en_validation', 'publie', 'refuse')),
  reason text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.colis_parcels
  add column place text not null default 'expediteur' check (place in ('expediteur', 'relais_depart', 'coursier', 'gare_depart', 'autocar', 'gare_arrivee', 'relais_arrivee', 'destinataire')),
  add column holder_id uuid references public.profiles(id),
  add column pickup_mode text not null default 'gare' check (pickup_mode in ('gare', 'domicile', 'relais')),
  add column delivery_mode text not null default 'gare' check (delivery_mode in ('gare', 'domicile', 'relais')),
  add column sender_code text not null default lpad((floor(random() * 10000))::int::text, 4, '0'),
  add column arrival_state text check (arrival_state in ('bon', 'abime', 'manquant')),
  add column shelf text;
grant select (place, pickup_mode, delivery_mode, arrival_state, shelf) on public.colis_parcels to authenticated;
update public.colis_parcels set place = case status when 'depose' then 'gare_depart' when 'en_transit' then 'autocar' when 'arrive' then 'gare_arrivee' when 'livre' then 'destinataire' else 'expediteur' end;

create table public.colis_legs (                       -- un trajet de coursier : collecte ou livraison
  id uuid primary key default gen_random_uuid(),
  parcel_id uuid not null references public.colis_parcels(id),
  kind text not null check (kind in ('collecte', 'livraison')),
  relay_id uuid references public.colis_relays(id),    -- vide : domicile
  city text not null,
  zone text not null,
  address text not null,
  landmark text,
  contact_name text not null,
  contact_phone text not null,
  slot_at timestamptz,                                 -- début du créneau de deux heures
  fee_fcfa int not null check (fee_fcfa > 0),
  status text not null default 'attente' check (status in ('attente', 'disponible', 'prise', 'recupere', 'retour', 'terminee', 'echouee', 'annulee')),
  courier_id uuid references public.profiles(id),
  attempts int not null default 0,
  last_failure text,
  courier_net_fcfa int not null default 0,
  relay_net_fcfa int not null default 0,
  commission_fcfa int not null default 0,
  refunded_fcfa int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index colis_legs_live_idx on public.colis_legs (parcel_id, kind) where status in ('attente', 'disponible', 'prise', 'recupere', 'retour');
create index colis_legs_courier_idx on public.colis_legs (courier_id, updated_at desc);
create index colis_legs_open_idx on public.colis_legs (city, status);
create index colis_legs_relay_idx on public.colis_legs (relay_id);
create table public.colis_photos (
  id uuid primary key default gen_random_uuid(),
  parcel_id uuid not null references public.colis_parcels(id),
  path text not null unique,
  by_id uuid not null references public.profiles(id),
  place text not null,
  created_at timestamptz not null default now()
);
create index colis_photos_idx on public.colis_photos (parcel_id);
alter table public.colis_couriers enable row level security;
alter table public.colis_relays enable row level security;
alter table public.colis_legs enable row level security;
alter table public.colis_photos enable row level security;
revoke all on public.colis_couriers, public.colis_relays, public.colis_legs, public.colis_photos from anon, authenticated;
grant select on public.colis_couriers, public.colis_relays to authenticated;
create policy colis_couriers_select on public.colis_couriers for select to authenticated using (profile_id = auth.uid() or public.is_staff());
create policy colis_relays_select on public.colis_relays for select to authenticated using (owner_id = auth.uid() or public.is_staff());

-- ========================= INTERNES =========================
create or replace function public.colis_slot(p_date date, p_hour int) returns timestamptz
language sql stable set search_path = public as $$ select make_timestamptz(extract(year from p_date)::int, extract(month from p_date)::int, extract(day from p_date)::int, p_hour, 0, 0, 'Africa/Abidjan') $$;
create or replace function public.colis_leg_fee(p_mode text, p_size colis_size) returns int
language sql immutable set search_path = public as $$
  select case p_mode when 'domicile' then case p_size when 'petit' then 1000 when 'moyen' then 1500 else 2500 end
                     when 'relais' then case p_size when 'petit' then 700 when 'moyen' then 1000 else 1500 end else 0 end
$$;
create or replace function public.colis_courier_net(p_fee int, p_relay boolean) returns int
language sql immutable set search_path = public as $$ select p_fee - round(p_fee * 0.12)::int - case when p_relay then 200 else 0 end $$;
create or replace function public.colis_note(p_parcel uuid, p_note text) returns void
language sql security definer set search_path = public as $$
  insert into public.colis_events (parcel_id, status, actor_id, note) select id, status, auth.uid(), p_note from public.colis_parcels where id = p_parcel
$$;
create or replace function public.colis_relay_ok(p_relay uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.colis_relays r join public.profiles p on p.id = r.owner_id and p.status = 'actif'
                 join public.profile_roles x on x.profile_id = r.owner_id and x.role = 'point_relais' and x.status = 'actif' where r.id = p_relay and r.status = 'publie' and r.active)
$$;
-- Le compte peut-il travailler comme coursier ? Une pièce renouvelée en cours de vérification ne bloque pas.
create or replace function public.colis_courier_check() returns void
language plpgsql stable security definer set search_path = public as $$
declare v_bad text[];
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id where r.profile_id = auth.uid() and r.role = 'coursier' and r.status = 'actif' and p.status = 'actif') then
    raise exception 'Rôle Coursier non activé : demandez-le depuis Mon compte';
  end if;
  v_bad := public.doc_blocked(auth.uid(), 'role', 'coursier');
  if v_bad is not null then raise exception 'Document expiré ou refusé : %. Renouvelez-le pour continuer', array_to_string(v_bad, ', '); end if;
end;
$$;
-- Prévient les coursiers en ligne de la ville.
create or replace function public.colis_offer(p_leg uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; r record;
begin
  select * into l from public.colis_legs where id = p_leg;
  for r in select c.profile_id from public.colis_couriers c join public.profile_roles x on x.profile_id = c.profile_id and x.role = 'coursier' and x.status = 'actif'
           where c.online and c.city = l.city and c.profile_id <> (select sender_id from public.colis_parcels where id = l.parcel_id) order by (c.zone = l.zone) desc limit 50 loop
    perform public.notif_send(r.profile_id, 'mission:' || l.id, case l.kind when 'collecte' then 'Colis à collecter' else 'Colis à livrer' end, l.zone || ', ' || l.city, '/colis/coursier');
  end loop;
end;
$$;
create or replace function public.colis_unoffer(p_leg uuid) returns void
language sql security definer set search_path = public as $$ delete from public.notifications where topic = 'mission:' || p_leg and read_at is null $$;
-- Trajet terminé : coursier payé. Le relais est payé à part, quand il a fini.
create or replace function public.colis_pay_courier(p_leg uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; v_net int; v_ref text;
begin
  select * into l from public.colis_legs where id = p_leg for update;
  select ref into v_ref from public.colis_parcels where id = l.parcel_id;
  v_net := public.colis_courier_net(l.fee_fcfa, l.relay_id is not null);
  perform public.wallet_post(l.courier_id, v_net, 'revenu', case l.kind when 'collecte' then 'Collecte ' else 'Livraison ' end || v_ref, auth.uid());
  update public.colis_legs set status = p_status, courier_net_fcfa = v_net, commission_fcfa = round(fee_fcfa * 0.12), updated_at = now() where id = p_leg;
end;
$$;
create or replace function public.colis_pay_relay(p_leg uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs;
begin
  select * into l from public.colis_legs where id = p_leg for update;
  if l.relay_id is null or l.relay_net_fcfa > 0 then return; end if;
  perform public.wallet_post((select owner_id from public.colis_relays where id = l.relay_id), 200, 'revenu', 'Point relais ' || (select ref from public.colis_parcels where id = l.parcel_id), auth.uid());
  update public.colis_legs set relay_net_fcfa = 200 where id = p_leg;
end;
$$;
-- Un trajet de coursier n'aura pas lieu : son prix est rendu à l'expéditeur.
create or replace function public.colis_drop_leg(p_leg uuid) returns int
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels;
begin
  select * into l from public.colis_legs where id = p_leg for update;
  select * into c from public.colis_parcels where id = l.parcel_id for update;
  perform public.wallet_post(c.sender_id, l.fee_fcfa, 'remboursement', case l.kind when 'collecte' then 'Collecte annulée ' else 'Livraison annulée ' end || c.ref, auth.uid());
  update public.colis_legs set status = 'annulee', refunded_fcfa = fee_fcfa, updated_at = now() where id = p_leg;
  update public.colis_parcels set refunded_fcfa = refunded_fcfa + l.fee_fcfa, updated_at = now(),
         pickup_mode = case when l.kind = 'collecte' then 'gare' else pickup_mode end, delivery_mode = case when l.kind = 'livraison' then 'gare' else delivery_mode end where id = c.id;
  perform public.colis_unoffer(p_leg);
  perform public.notif_send(l.courier_id, 'mission:' || l.id, 'Mission annulée', c.ref || ' : ce trajet n''est plus nécessaire', '/colis/coursier');
  return l.fee_fcfa;
end;
$$;

create or replace function public.colis_refund(p_parcel uuid, p_status colis_status, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels; l record;
begin
  select * into c from public.colis_parcels where id = p_parcel for update;
  perform public.wallet_post(c.sender_id, c.total_fcfa - c.refunded_fcfa, 'remboursement', 'Remboursement colis ' || c.ref, auth.uid());
  update public.colis_parcels set status = p_status, refunded_fcfa = c.total_fcfa, updated_at = now() where id = p_parcel;
  for l in update public.colis_legs set status = 'annulee', refunded_fcfa = fee_fcfa, updated_at = now() where parcel_id = p_parcel and status in ('attente', 'disponible', 'prise', 'recupere', 'retour') returning id, courier_id loop
    perform public.colis_unoffer(l.id);
    perform public.notif_send(l.courier_id, 'mission:' || l.id, 'Mission annulée', c.ref || case when c.place = 'coursier' then ' : rendez le colis à l''expéditeur contre son code' else ' : ce trajet n''est plus nécessaire' end, '/colis/coursier', true);
  end loop;
  perform public.colis_event(p_parcel, p_status, auth.uid(), p_note || case when c.place not in ('expediteur', 'autocar') then '. Colis à rendre à l''expéditeur' else '' end);
end;
$$;

create or replace function public.colis_on_departure() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  if new.status = old.status then return new; end if;
  if new.status = 'en_route' then
    for r in select id from public.colis_parcels where departure_id = new.id and status = 'enregistre' for update loop
      perform public.colis_refund(r.id, 'annule', 'Colis non déposé avant le départ : remboursé');
    end loop;
    for r in select id from public.colis_parcels where departure_id = new.id and status = 'depose' for update loop
      update public.colis_parcels set status = 'en_transit', place = 'autocar', updated_at = now() where id = r.id;
      perform public.colis_event(r.id, 'en_transit', null, 'L''autocar a quitté la gare');
    end loop;
  elsif new.status = 'termine' then
    for r in select id, delivery_mode from public.colis_parcels where departure_id = new.id and status = 'en_transit' for update loop
      update public.colis_parcels set status = 'arrive', place = 'gare_arrivee', updated_at = now() where id = r.id;
      perform public.colis_event(r.id, 'arrive', null, case r.delivery_mode when 'gare' then 'Arrivé en gare : retrait avec le code' when 'relais' then 'Arrivé en gare : il part vers le point relais' else 'Arrivé en gare : livraison à venir' end);
      update public.colis_legs set status = 'disponible', updated_at = now() where parcel_id = r.id and kind = 'livraison' and status = 'attente';
      perform public.colis_offer(l.id) from public.colis_legs l where l.parcel_id = r.id and l.kind = 'livraison' and l.status = 'disponible';
    end loop;
  elsif new.status = 'annule' then
    for r in select id from public.colis_parcels where departure_id = new.id and status in ('enregistre', 'depose') for update loop
      perform public.colis_refund(r.id, 'annule', 'Départ annulé par la compagnie : remboursé');
    end loop;
  end if;
  return new;
end;
$$;

-- Contrôle une adresse ou un relais demandé et renvoie le trajet à créer (ligne non enregistrée).
create or replace function public.colis_leg_build(p_parcel uuid, p_kind text, j jsonb) returns public.colis_legs
language plpgsql stable security definer set search_path = public as $$
declare c public.colis_parcels; d public.bus_departures; l public.colis_legs; r public.colis_relays; me public.profiles; v_arrival timestamptz;
begin
  select * into c from public.colis_parcels where id = p_parcel; select * into d from public.bus_departures where id = c.departure_id; select * into me from public.profiles where id = c.sender_id;
  l.parcel_id := p_parcel; l.kind := p_kind; l.city := case p_kind when 'collecte' then d.origin else d.destination end; l.status := 'attente';
  l.fee_fcfa := public.colis_leg_fee(j->>'mode', c.size);
  if j->>'mode' = 'relais' then
    if coalesce(j->>'relay', '') !~ '^[0-9a-f-]{36}$' or not public.colis_relay_ok((j->>'relay')::uuid) then raise exception 'Choisissez un point relais ouvert'; end if;
    select * into r from public.colis_relays where id = (j->>'relay')::uuid;
    if r.city <> l.city then raise exception 'Ce point relais n''est pas à %', l.city; end if;
    if p_kind = 'collecte' and d.departs_at < now() + interval '5 hours' then raise exception 'Départ trop proche pour un dépôt en point relais : déposez le colis en gare'; end if;
    l.relay_id := r.id; l.zone := r.zone; l.address := r.name || ', ' || r.address; l.landmark := r.hours; l.contact_name := r.name; l.contact_phone := r.phone;
    return l;
  end if;
  if j->>'mode' is distinct from 'domicile' then raise exception 'Mode de collecte ou de livraison inconnu'; end if;
  l.zone := trim(coalesce(j->>'zone', '')); l.address := left(trim(coalesce(j->>'address', '')), 200); l.landmark := nullif(left(trim(coalesce(j->>'landmark', '')), 200), '');
  if l.city = 'Abidjan' and not exists (select 1 from public.vtc_zones where name = l.zone) then raise exception 'Choisissez le quartier à Abidjan'; end if;
  if length(l.zone) not between 2 and 60 then raise exception 'Indiquez le quartier'; end if;
  if length(l.address) < 5 then raise exception 'Indiquez l''adresse (rue, immeuble, porte)'; end if;
  l.contact_name := coalesce(nullif(left(trim(coalesce(j->>'name', '')), 60), ''), case p_kind when 'collecte' then me.full_name else c.recipient_name end);
  l.contact_phone := regexp_replace(coalesce(nullif(trim(coalesce(j->>'phone', '')), ''), case p_kind when 'collecte' then me.phone else c.recipient_phone end, ''), '[ .-]', '', 'g');
  if l.contact_phone !~ '^\+?[0-9]{8,15}$' then raise exception 'Indiquez un téléphone pour la %', p_kind; end if;
  if coalesce(j->>'date', '') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(j->>'hour', '') not in ('8', '10', '12', '14', '16', '18') then raise exception 'Choisissez un jour et un créneau de %', p_kind; end if;
  l.slot_at := public.colis_slot((j->>'date')::date, (j->>'hour')::int);
  if p_kind = 'collecte' then
    if l.slot_at < now() then raise exception 'Ce créneau de collecte est déjà commencé : choisissez le suivant'; end if;
    if l.slot_at + interval '4 hours' > d.departs_at then raise exception 'La collecte doit finir au moins 2 h avant le départ de l''autocar'; end if;
  else
    v_arrival := greatest(d.arrives_at + make_interval(mins => d.delay_min), now());
    if l.slot_at < v_arrival or l.slot_at > v_arrival + interval '7 days' then raise exception 'La livraison se fait dans les 7 jours après l''arrivée de l''autocar'; end if;
  end if;
  return l;
end;
$$;

-- ========================= EXPÉDITEUR =========================
create or replace function public.colis_fees(p_size colis_size) returns table (domicile int, relais int)
language sql stable security definer set search_path = public as $$ select public.colis_leg_fee('domicile', p_size), public.colis_leg_fee('relais', p_size) where auth.uid() is not null $$;
create or replace function public.colis_relay_list(p_city text) returns table (id uuid, name text, zone text, address text, hours text)
language sql stable security definer set search_path = public as $$
  select r.id, r.name, r.zone, r.address, r.hours from public.colis_relays r where auth.uid() is not null and r.city = p_city and public.colis_relay_ok(r.id) order by r.zone, r.name
$$;

create or replace function public.colis_send(
  p_departure uuid, p_recipient_name text, p_recipient_phone text, p_weight numeric, p_size colis_size, p_service colis_service, p_tier colis_tier, p_declared int,
  p_forbidden_ack boolean, p_pickup jsonb default null, p_delivery jsonb default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; l public.colis_legs; v_fee int := 0; k text; j jsonb; v_ref text;
begin
  v_id := public.colis_create(p_departure, p_recipient_name, p_recipient_phone, p_weight, p_size, p_service, p_tier, p_declared, p_forbidden_ack);
  foreach k in array array['collecte', 'livraison'] loop
    j := case k when 'collecte' then p_pickup else p_delivery end;
    if coalesce(j->>'mode', 'gare') = 'gare' then continue; end if;
    l := public.colis_leg_build(v_id, k, j);
    if k = 'collecte' and l.relay_id is null then l.status := 'disponible'; end if;
    insert into public.colis_legs (parcel_id, kind, relay_id, city, zone, address, landmark, contact_name, contact_phone, slot_at, fee_fcfa, status)
    values (v_id, k, l.relay_id, l.city, l.zone, l.address, l.landmark, l.contact_name, l.contact_phone, l.slot_at, l.fee_fcfa, l.status) returning * into l;
    v_fee := v_fee + l.fee_fcfa;
    if k = 'collecte' then update public.colis_parcels set pickup_mode = j->>'mode' where id = v_id; else update public.colis_parcels set delivery_mode = j->>'mode' where id = v_id; end if;
    if l.status = 'disponible' then perform public.colis_offer(l.id); end if;
    if k = 'collecte' and l.relay_id is not null then perform public.notif_send((select owner_id from public.colis_relays where id = l.relay_id), 'relais:' || l.id, 'Un colis va être déposé chez vous', (select ref from public.colis_parcels where id = v_id), '/colis/relais'); end if;
  end loop;
  if v_fee > 0 then
    select ref into v_ref from public.colis_parcels where id = v_id;
    if (select balance_fcfa from public.wallets where profile_id = auth.uid()) < v_fee then raise exception 'Solde Wallet insuffisant : il manque de quoi payer la collecte ou la livraison (% FCFA)', v_fee; end if;
    perform public.wallet_post(auth.uid(), -v_fee, 'paiement', 'Collecte et livraison ' || v_ref, auth.uid());
    update public.colis_parcels set total_fcfa = total_fcfa + v_fee where id = v_id;
  end if;
  return v_id;
end;
$$;

-- Codes de l'expéditeur : code de retrait (destinataire, ou retour du colis) et code de collecte (coursier).
create or replace function public.colis_my_otp(p_parcel uuid) returns text
language sql stable security definer set search_path = public as $$
  select otp from public.colis_parcels where id = p_parcel and sender_id = auth.uid() and (status not in ('livre', 'annule') or (status = 'annule' and place not in ('expediteur', 'autocar')))
$$;
create or replace function public.colis_my_pickup_code(p_parcel uuid) returns text
language sql stable security definer set search_path = public as $$
  select sender_code from public.colis_parcels where id = p_parcel and sender_id = auth.uid() and status = 'enregistre' and place = 'expediteur' and pickup_mode = 'domicile'
$$;
create or replace function public.colis_parcel_legs(p_parcel uuid)
returns table (id uuid, kind text, mode text, zone text, address text, landmark text, contact_name text, contact_phone text, slot_at timestamptz, fee_fcfa int, status text, attempts int, last_failure text, courier_name text, courier_phone text)
language sql stable security definer set search_path = public as $$
  select l.id, l.kind, case when l.relay_id is null then 'domicile' else 'relais' end, l.zone, l.address, l.landmark, l.contact_name, l.contact_phone, l.slot_at, l.fee_fcfa, l.status, l.attempts, l.last_failure,
         case when l.status in ('prise', 'recupere', 'retour') then split_part(u.full_name, ' ', 1) end, case when l.status in ('prise', 'recupere', 'retour') then u.phone end
  from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id left join public.profiles u on u.id = l.courier_id
  where l.parcel_id = p_parcel and (c.sender_id = auth.uid() or public.is_staff()) order by l.kind, l.created_at
$$;

create or replace function public.colis_cancel(p_parcel uuid) returns void
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels; l public.colis_legs; v_keep int; v_net int;
begin
  select * into c from public.colis_parcels where id = p_parcel for update;
  if not found or c.sender_id is distinct from auth.uid() then raise exception 'Colis introuvable'; end if;
  if c.status <> 'enregistre' or c.place <> 'expediteur' then raise exception 'Colis déjà pris en charge : annulation impossible'; end if;
  select * into l from public.colis_legs where parcel_id = p_parcel and kind = 'collecte' and status = 'prise' for update;
  if l.id is null then perform public.colis_refund(p_parcel, 'annule', 'Annulé par l''expéditeur : remboursé'); return; end if;
  -- un coursier s'est engagé : il reçoit la moitié du prix de la collecte (net de 12 %)
  v_keep := l.fee_fcfa / 2; v_net := v_keep - round(v_keep * 0.12)::int;
  perform public.colis_refund(p_parcel, 'annule', 'Annulé par l''expéditeur');
  perform public.wallet_post(c.sender_id, -v_keep, 'paiement', 'Annulation tardive de la collecte ' || c.ref, auth.uid());
  perform public.wallet_post(l.courier_id, v_net, 'revenu', 'Collecte annulée ' || c.ref, auth.uid());
  update public.colis_legs set refunded_fcfa = fee_fcfa - v_keep, courier_net_fcfa = v_net, commission_fcfa = v_keep - v_net where id = l.id;
  update public.colis_parcels set refunded_fcfa = refunded_fcfa - v_keep where id = p_parcel;
end;
$$;

-- Changer l'adresse ou le créneau, tant qu'aucun coursier n'a pris le trajet.
create or replace function public.colis_change_leg(p_leg uuid, p_place jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; n public.colis_legs; c public.colis_parcels;
begin
  select * into l from public.colis_legs where id = p_leg for update;
  select * into c from public.colis_parcels where id = l.parcel_id;
  if l.id is null or c.sender_id is distinct from auth.uid() then raise exception 'Trajet introuvable'; end if;
  if l.relay_id is not null or l.status not in ('attente', 'disponible') then raise exception 'Un coursier s''en occupe déjà : ce trajet ne peut plus être modifié'; end if;
  n := public.colis_leg_build(l.parcel_id, l.kind, p_place || '{"mode": "domicile"}');
  update public.colis_legs set zone = n.zone, address = n.address, landmark = n.landmark, contact_name = n.contact_name, contact_phone = n.contact_phone, slot_at = n.slot_at, updated_at = now() where id = p_leg;
  perform public.colis_note(l.parcel_id, case l.kind when 'collecte' then 'Collecte modifiée par l''expéditeur' else 'Livraison modifiée par l''expéditeur' end);
end;
$$;
-- Renoncer au coursier : dépôt ou retrait en gare, prix du trajet rendu.
create or replace function public.colis_to_station(p_leg uuid) returns int
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; v int;
begin
  select * into l from public.colis_legs where id = p_leg for update;
  if l.id is null or not exists (select 1 from public.colis_parcels where id = l.parcel_id and sender_id = auth.uid()) then raise exception 'Trajet introuvable'; end if;
  if l.status not in ('attente', 'disponible') then raise exception 'Un coursier s''en occupe déjà : ce trajet ne peut plus être modifié'; end if;
  if l.kind = 'collecte' and (select place from public.colis_parcels where id = l.parcel_id) <> 'expediteur' then raise exception 'Le colis est déjà au point relais'; end if;
  v := public.colis_drop_leg(p_leg);
  perform public.colis_note(l.parcel_id, case l.kind when 'collecte' then 'Le colis sera déposé en gare par l''expéditeur' else 'Le colis sera retiré en gare' end);
  return v;
end;
$$;

-- ========================= COURSIER =========================
create or replace function public.colis_courier_save(p_city text, p_zone text, p_vehicle text, p_plate text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.colis_courier_check();
  if p_city is null or p_city not in ('Abidjan', 'Bouaké', 'Korhogo', 'San Pédro', 'Yamoussoukro') then raise exception 'Choisissez votre ville'; end if;
  if p_city = 'Abidjan' and not exists (select 1 from public.vtc_zones where name = p_zone) then raise exception 'Choisissez votre quartier à Abidjan'; end if;
  if length(trim(coalesce(p_zone, ''))) not between 2 and 60 then raise exception 'Indiquez votre quartier'; end if;
  if p_vehicle is null or p_vehicle not in ('moto', 'camionnette') then raise exception 'Choisissez moto ou camionnette'; end if;
  if length(trim(coalesce(p_plate, ''))) not between 3 and 20 then raise exception 'Indiquez la plaque'; end if;
  if exists (select 1 from public.colis_legs where courier_id = auth.uid() and status in ('prise', 'recupere', 'retour')) then raise exception 'Terminez vos missions en cours avant de changer de ville ou de véhicule'; end if;
  insert into public.colis_couriers (profile_id, city, zone, vehicle, plate) values (auth.uid(), p_city, trim(p_zone), p_vehicle, upper(trim(p_plate)))
  on conflict (profile_id) do update set city = excluded.city, zone = excluded.zone, vehicle = excluded.vehicle, plate = excluded.plate, updated_at = now();
end;
$$;
create or replace function public.colis_courier_online(p_online boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_online then perform public.colis_courier_check(); end if;
  update public.colis_couriers set online = coalesce(p_online, false), updated_at = now() where profile_id = auth.uid();
  if not found then raise exception 'Enregistrez d''abord votre ville et votre véhicule'; end if;
end;
$$;
-- Charge en cours (kg) et capacité.
create or replace function public.colis_load(p_courier uuid) returns table (kg numeric, capacity int)
language sql stable security definer set search_path = public as $$
  select coalesce((select sum(coalesce(c.verified_weight_kg, c.weight_kg)) from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id where l.courier_id = p_courier and l.status in ('prise', 'recupere', 'retour')), 0),
         case vehicle when 'moto' then 25 else 500 end from public.colis_couriers where profile_id = p_courier
$$;
-- Missions de ma ville : quartier seulement, l'adresse se découvre après acceptation.
create or replace function public.colis_missions()
returns table (id uuid, kind text, mode text, zone text, weight_kg numeric, size colis_size, fragile boolean, slot_at timestamptz, departs_at timestamptz, net_fcfa int, near boolean)
language sql stable security definer set search_path = public as $$
  select l.id, l.kind, case when l.relay_id is null then 'domicile' else 'relais' end, l.zone, coalesce(c.verified_weight_kg, c.weight_kg), c.size, c.service in ('fragile', 'express_fragile'), l.slot_at, d.departs_at,
         public.colis_courier_net(l.fee_fcfa, l.relay_id is not null), l.zone = me.zone
  from public.colis_couriers me join public.profile_roles x on x.profile_id = me.profile_id and x.role = 'coursier' and x.status = 'actif'
  join public.colis_legs l on l.city = me.city and l.status = 'disponible' join public.colis_parcels c on c.id = l.parcel_id join public.bus_departures d on d.id = c.departure_id
  cross join lateral public.colis_load(me.profile_id) q
  where me.profile_id = auth.uid() and c.sender_id <> auth.uid() and q.kg + coalesce(c.verified_weight_kg, c.weight_kg) <= q.capacity
    and (l.kind = 'livraison' or (d.status = 'programme' and d.departs_at > now() + interval '90 minutes'))
  order by l.zone = me.zone desc, coalesce(l.slot_at, d.departs_at) limit 40
$$;
create or replace function public.colis_take(p_leg uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels; q record;
begin
  perform public.colis_courier_check();
  perform pg_advisory_xact_lock(hashtext('coursier' || auth.uid()::text));
  select * into l from public.colis_legs where id = p_leg for update;
  if l.id is null or l.status <> 'disponible' then raise exception 'Mission déjà prise ou annulée'; end if;
  select * into c from public.colis_parcels where id = l.parcel_id;
  if c.sender_id = auth.uid() then raise exception 'Vous ne pouvez pas transporter votre propre colis'; end if;
  if not exists (select 1 from public.colis_couriers where profile_id = auth.uid() and city = l.city) then raise exception 'Cette mission n''est pas dans votre ville'; end if;
  select * into q from public.colis_load(auth.uid());
  if q.kg + coalesce(c.verified_weight_kg, c.weight_kg) > q.capacity then raise exception 'Capacité dépassée : % kg déjà pris sur %', q.kg, q.capacity; end if;
  if (select count(*) from public.colis_legs where courier_id = auth.uid() and status in ('prise', 'recupere', 'retour')) >= 15 then raise exception 'Quinze missions en cours maximum'; end if;
  update public.colis_legs set status = 'prise', courier_id = auth.uid(), updated_at = now() where id = p_leg;
  perform public.colis_unoffer(p_leg);
  perform public.notif_send(c.sender_id, 'coursier:' || p_leg, case l.kind when 'collecte' then 'Un coursier viendra chercher votre colis' else 'Un coursier va livrer votre colis' end, c.ref || coalesce(', créneau du ' || public.notif_at(l.slot_at), ''), '/colis');
end;
$$;
-- Le coursier renonce avant d'avoir le colis : la mission est reproposée.
create or replace function public.colis_untake(p_leg uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_parcel uuid;
begin
  update public.colis_legs set status = 'disponible', courier_id = null, updated_at = now() where id = p_leg and courier_id = auth.uid() and status = 'prise' returning parcel_id into v_parcel;
  if not found then raise exception 'Mission introuvable, ou colis déjà récupéré'; end if;
  perform public.colis_offer(p_leg);
  perform public.notif_send((select sender_id from public.colis_parcels where id = v_parcel), 'coursier:' || p_leg, 'Le coursier a renoncé : nous en cherchons un autre', (select ref from public.colis_parcels where id = v_parcel), '/colis');
end;
$$;
create or replace function public.colis_my_missions()
returns table (id uuid, parcel_id uuid, ref text, kind text, mode text, status text, zone text, address text, landmark text, contact_name text, contact_phone text, slot_at timestamptz, weight_kg numeric, size colis_size, service colis_service,
               departs_at timestamptz, trip text, company text, station text, attempts int, last_failure text, net_fcfa int, arrival_state text, to_return boolean)
language sql stable security definer set search_path = public as $$
  select l.id, c.id, c.ref, l.kind, case when l.relay_id is null then 'domicile' else 'relais' end, l.status, l.zone, l.address, l.landmark, l.contact_name, l.contact_phone, l.slot_at, coalesce(c.verified_weight_kg, c.weight_kg), c.size, c.service,
         d.departs_at, d.origin || ' → ' || d.destination, b.name, b.address, l.attempts, l.last_failure, public.colis_courier_net(l.fee_fcfa, l.relay_id is not null), c.arrival_state, l.status = 'annulee'
  from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id join public.bus_departures d on d.id = c.departure_id join public.bus_companies b on b.id = d.company_id
  where l.courier_id = auth.uid() and (l.status in ('prise', 'recupere', 'retour') or (l.status = 'annulee' and c.place = 'coursier' and c.holder_id = auth.uid()))
  order by l.slot_at nulls last, l.created_at
$$;
-- Chez l'expéditeur : son code et la pesée.
create or replace function public.colis_pick(p_leg uuid, p_code text, p_weight numeric) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels;
begin
  select * into l from public.colis_legs where id = p_leg and courier_id = auth.uid() for update;
  if l.id is null or l.status <> 'prise' or l.kind <> 'collecte' or l.relay_id is not null then raise exception 'Mission introuvable ou pas à cette étape'; end if;
  select * into c from public.colis_parcels where id = l.parcel_id for update;
  if c.sender_code <> trim(coalesce(p_code, '')) then raise exception 'Code de collecte incorrect'; end if;
  if p_weight is null or p_weight <= 0 or p_weight > 30 then raise exception 'Poids vérifié de 0,1 à 30 kg'; end if;
  if p_weight > c.weight_kg * 1.3 then raise exception 'Écart de poids supérieur à 30 %% (déclaré % kg) : ne prenez pas ce colis, l''expéditeur doit refaire un envoi', c.weight_kg; end if;
  update public.colis_legs set status = 'recupere', updated_at = now() where id = p_leg;
  update public.colis_parcels set place = 'coursier', holder_id = auth.uid(), updated_at = now() where id = c.id;
  perform public.colis_note(c.id, 'Collecté par le coursier (' || p_weight || ' kg), en route vers la gare');
  perform public.notif_send(c.sender_id, 'coursier:' || p_leg, 'Colis collecté', c.ref || ', en route vers la gare', '/colis');
end;
$$;
-- Remise à domicile contre le code du destinataire ; la compagnie est payée au même moment qu'en gare.
create or replace function public.colis_finish(p_parcel uuid, p_note text) returns int
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels; v_comm int; v_net int;
begin
  select * into c from public.colis_parcels where id = p_parcel for update;
  v_comm := round(c.transport_fcfa * 0.12); v_net := c.transport_fcfa - v_comm;
  perform public.wallet_post((select b.owner_id from public.bus_departures d join public.bus_companies b on b.id = d.company_id where d.id = c.departure_id), v_net, 'revenu', 'Colis ' || c.ref, auth.uid());
  update public.colis_parcels set status = 'livre', place = 'destinataire', holder_id = null, company_net_fcfa = v_net, commission_fcfa = v_comm, updated_at = now() where id = p_parcel;
  perform public.colis_event(p_parcel, 'livre', auth.uid(), p_note);
  return v_net;
end;
$$;
create or replace function public.colis_leg_deliver(p_leg uuid, p_otp text) returns int
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels;
begin
  select * into l from public.colis_legs where id = p_leg and courier_id = auth.uid() for update;
  if l.id is null or l.status not in ('recupere', 'retour') or l.kind <> 'livraison' or l.relay_id is not null then raise exception 'Mission introuvable ou pas à cette étape'; end if;
  select * into c from public.colis_parcels where id = l.parcel_id for update;
  if c.otp <> trim(coalesce(p_otp, '')) then raise exception 'Code de retrait incorrect'; end if;
  perform public.colis_finish(c.id, 'Livré à domicile contre le code du destinataire');
  perform public.colis_pay_courier(p_leg, 'terminee');
  return (select courier_net_fcfa from public.colis_legs where id = p_leg);
end;
$$;
create or replace function public.colis_leg_fail(p_leg uuid, p_reason text) returns boolean
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels; v_reason text;
begin
  select * into l from public.colis_legs where id = p_leg and courier_id = auth.uid() for update;
  if l.id is null or l.status <> 'recupere' or l.kind <> 'livraison' or l.relay_id is not null then raise exception 'Mission introuvable ou pas à cette étape'; end if;
  v_reason := case p_reason when 'absent' then 'destinataire absent' when 'adresse' then 'adresse introuvable' when 'refus' then 'colis refusé' when 'injoignable' then 'destinataire injoignable' end;
  if v_reason is null then raise exception 'Choisissez un motif'; end if;
  if l.attempts = 1 and l.updated_at > now() - interval '2 hours' then raise exception 'Attendez au moins 2 h entre deux passages'; end if;
  select * into c from public.colis_parcels where id = l.parcel_id;
  update public.colis_legs set attempts = attempts + 1, last_failure = v_reason, status = case when attempts + 1 >= 2 or p_reason = 'refus' then 'retour' else 'recupere' end, updated_at = now() where id = p_leg returning * into l;
  perform public.colis_note(c.id, 'Passage ' || l.attempts || ' sans succès : ' || v_reason || case when l.status = 'retour' then '. Retour en gare, à retirer avec le code' else '. Un second passage est prévu' end);
  perform public.notif_send(c.sender_id, 'coursier:' || p_leg, 'Livraison impossible : ' || v_reason, c.ref || case when l.status = 'retour' then '. Le colis retourne en gare' else '. Prévenez le destinataire, le coursier repassera' end, '/colis');
  return l.status = 'retour';
end;
$$;
create or replace function public.colis_courier_stats() returns table (period text, missions int, net_fcfa bigint, failed int)
language sql stable security definer set search_path = public as $$
  select x.p, count(l.id) filter (where l.status = 'terminee')::int, coalesce(sum(l.courier_net_fcfa), 0), count(l.id) filter (where l.status = 'echouee')::int
  from (values (1, 'Aujourd''hui', date_trunc('day', now() at time zone 'Africa/Abidjan') at time zone 'Africa/Abidjan'), (2, '7 jours', now() - interval '7 days'), (3, '30 jours', now() - interval '30 days'), (4, 'Total', '-infinity'::timestamptz)) x(o, p, since)
  left join public.colis_legs l on l.courier_id = auth.uid() and l.status in ('terminee', 'echouee', 'annulee') and l.updated_at >= x.since group by x.o, x.p order by x.o
$$;

-- ========================= POINT RELAIS =========================
create or replace function public.colis_relay_save(p_name text, p_city text, p_zone text, p_address text, p_hours text, p_phone text) returns void
language plpgsql security definer set search_path = public as $$
declare v_phone text := regexp_replace(coalesce(p_phone, ''), '[ .-]', '', 'g');
begin
  if not exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id where r.profile_id = auth.uid() and r.role = 'point_relais' and r.status = 'actif' and p.status = 'actif') then raise exception 'Rôle Point relais non activé : demandez-le depuis Mon compte'; end if;
  if p_city is null or p_city not in ('Abidjan', 'Bouaké', 'Korhogo', 'San Pédro', 'Yamoussoukro') then raise exception 'Choisissez la ville'; end if;
  if p_city = 'Abidjan' and not exists (select 1 from public.vtc_zones where name = p_zone) then raise exception 'Choisissez le quartier à Abidjan'; end if;
  if length(trim(coalesce(p_name, ''))) not between 2 and 60 or length(trim(coalesce(p_zone, ''))) not between 2 and 60 or length(trim(coalesce(p_address, ''))) not between 5 and 200 or length(trim(coalesce(p_hours, ''))) not between 3 and 80 then raise exception 'Remplissez le nom, le quartier, l''adresse et les horaires'; end if;
  if v_phone !~ '^\+?[0-9]{8,15}$' then raise exception 'Numéro de téléphone invalide'; end if;
  if exists (select 1 from public.colis_relays r join public.colis_legs l on l.relay_id = r.id where r.owner_id = auth.uid() and (r.city, r.zone, r.address) is distinct from (p_city, trim(p_zone), trim(p_address)) and l.status in ('attente', 'disponible', 'prise', 'recupere')) then raise exception 'Des colis sont prévus à cette adresse : attendez qu''ils soient remis'; end if;
  insert into public.colis_relays as r (owner_id, name, city, zone, address, hours, phone) values (auth.uid(), trim(p_name), p_city, trim(p_zone), trim(p_address), trim(p_hours), v_phone)
  on conflict (owner_id) do update set name = excluded.name, city = excluded.city, zone = excluded.zone, address = excluded.address, hours = excluded.hours, phone = excluded.phone, reason = null,
    status = case when r.status = 'publie' and (r.name, r.city, r.zone, r.address) is not distinct from (excluded.name, excluded.city, excluded.zone, excluded.address) then 'publie' else 'en_validation' end;
  if (select status from public.colis_relays where owner_id = auth.uid()) = 'en_validation' then perform public.notif_team('relais:' || auth.uid(), 'Point relais à valider', trim(p_name) || ', ' || p_city); end if;
end;
$$;
create or replace function public.colis_relay_open(p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.colis_relays set active = coalesce(p_active, false) where owner_id = auth.uid();
  if not found then raise exception 'Enregistrez d''abord votre point relais'; end if;
end;
$$;
create or replace function public.colis_relay_decide(p_relay uuid, p_ok boolean, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.colis_relays;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_ok is not true and coalesce(trim(p_reason), '') = '' then raise exception 'Motif du refus obligatoire'; end if;
  update public.colis_relays set status = case when p_ok then 'publie' else 'refuse' end, reason = case when p_ok then null else left(trim(p_reason), 300) end where id = p_relay and status = 'en_validation' returning * into r;
  if not found then raise exception 'Point relais introuvable ou déjà traité'; end if;
  perform public.notif_send(r.owner_id, 'relais:' || r.id, case when p_ok then 'Votre point relais est ouvert' else 'Point relais refusé' end, coalesce(r.reason, r.name), '/colis/relais');
  perform public.log_admin('point relais ' || case when p_ok then 'validé' else 'refusé' end, r.owner_id, r.name);
end;
$$;
create or replace function public.colis_relay_parcels()
returns table (leg_id uuid, parcel_id uuid, ref text, kind text, leg_status text, parcel_status colis_status, place text, here boolean, who text, weight_kg numeric, departs_at timestamptz, courier text, since timestamptz)
language sql stable security definer set search_path = public as $$
  select l.id, c.id, c.ref, l.kind, l.status, c.status, c.place, c.holder_id is not distinct from r.owner_id, case l.kind when 'collecte' then split_part(s.full_name, ' ', 1) else c.recipient_name end, coalesce(c.verified_weight_kg, c.weight_kg), d.departs_at,
         case when l.status in ('prise', 'recupere') then split_part(k.full_name, ' ', 1) end, l.updated_at
  from public.colis_relays r join public.colis_legs l on l.relay_id = r.id join public.colis_parcels c on c.id = l.parcel_id join public.bus_departures d on d.id = c.departure_id
  join public.profiles s on s.id = c.sender_id left join public.profiles k on k.id = l.courier_id
  where r.owner_id = auth.uid() and (c.holder_id is not distinct from r.owner_id or l.status in ('attente', 'disponible', 'prise', 'recupere')) order by c.holder_id is not distinct from r.owner_id desc, l.updated_at limit 100
$$;
-- Le relais reçoit : de l'expéditeur (départ) ou du coursier (arrivée).
create or replace function public.colis_relay_receive(p_ref text, p_weight numeric) returns text
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels; l public.colis_legs; d public.bus_departures;
begin
  select * into c from public.colis_parcels where ref = upper(trim(p_ref)) for update;
  select x.* into l from public.colis_legs x join public.colis_relays r on r.id = x.relay_id and r.owner_id = auth.uid() where x.parcel_id = c.id and x.status in ('attente', 'recupere') for update of x;
  if l.id is null then raise exception 'Colis inconnu pour votre point relais, ou pas à cette étape'; end if;
  if l.kind = 'collecte' then
    if l.status <> 'attente' or c.place <> 'expediteur' then raise exception 'Colis déjà reçu'; end if;
    select * into d from public.bus_departures where id = c.departure_id;
    if d.status <> 'programme' or d.departs_at < now() + interval '3 hours' then raise exception 'Trop tard pour ce départ : l''expéditeur doit aller directement en gare'; end if;
    if p_weight is null or p_weight <= 0 or p_weight > 30 then raise exception 'Indiquez le poids pesé, de 0,1 à 30 kg'; end if;
    if p_weight > c.weight_kg * 1.3 then raise exception 'Écart de poids supérieur à 30 %% (déclaré % kg) : colis refusé, l''expéditeur doit refaire un envoi', c.weight_kg; end if;
    update public.colis_parcels set place = 'relais_depart', holder_id = auth.uid(), updated_at = now() where id = c.id;
    update public.colis_legs set status = 'disponible', updated_at = now() where id = l.id;
    perform public.colis_note(c.id, 'Déposé au point relais (' || p_weight || ' kg)');
    perform public.colis_offer(l.id);
    perform public.notif_send(c.sender_id, 'coursier:' || l.id, 'Colis reçu au point relais', c.ref, '/colis');
    return 'depart';
  end if;
  if l.status <> 'recupere' then raise exception 'Le coursier n''a pas encore ce colis'; end if;
  if l.courier_id = auth.uid() then raise exception 'Vous ne pouvez pas recevoir un colis que vous avez transporté'; end if;
  update public.colis_parcels set place = 'relais_arrivee', holder_id = auth.uid(), updated_at = now() where id = c.id;
  perform public.colis_pay_courier(l.id, 'terminee');
  perform public.colis_note(c.id, 'Arrivé au point relais : à retirer avec le code');
  perform public.notif_send(c.sender_id, 'coursier:' || l.id, 'Colis au point relais : à retirer avec le code', c.ref || ' pour ' || c.recipient_name, '/colis');
  return 'arrivee';
end;
$$;
create or replace function public.colis_relay_deliver(p_ref text, p_otp text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels; v_leg uuid;
begin
  select * into c from public.colis_parcels where ref = upper(trim(p_ref)) for update;
  if c.id is null or c.place <> 'relais_arrivee' or c.holder_id is distinct from auth.uid() then raise exception 'Ce colis n''est pas chez vous'; end if;
  if c.otp <> trim(coalesce(p_otp, '')) then raise exception 'Code de retrait incorrect'; end if;
  perform public.colis_finish(c.id, 'Remis au destinataire au point relais contre son code');
  select id into v_leg from public.colis_legs where parcel_id = c.id and kind = 'livraison' and status = 'terminee';
  perform public.colis_pay_relay(v_leg);
end;
$$;

-- ========================= GARE =========================
-- Remise d'un colis au coursier, par la gare (livraison) ou par le relais (collecte).
create or replace function public.colis_hand_over(p_leg uuid) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels;
begin
  select * into l from public.colis_legs where id = p_leg for update;
  select * into c from public.colis_parcels where id = l.parcel_id for update;
  if l.id is null or not ((l.kind = 'livraison' and public.bus_can_run(c.departure_id)) or (l.kind = 'collecte' and c.holder_id is not distinct from auth.uid() and c.place = 'relais_depart')) then raise exception 'Colis introuvable'; end if;
  if l.status <> 'prise' or l.courier_id = auth.uid() then raise exception 'Aucun coursier n''attend ce colis'; end if;
  if l.kind = 'livraison' and (c.place <> 'gare_arrivee' or c.arrival_state is not distinct from 'manquant') then raise exception 'Ce colis n''est pas en gare'; end if;
  update public.colis_legs set status = 'recupere', updated_at = now() where id = p_leg;
  update public.colis_parcels set place = 'coursier', holder_id = l.courier_id, shelf = null, updated_at = now() where id = c.id;
  if l.kind = 'collecte' then perform public.colis_pay_relay(p_leg); end if;
  perform public.colis_note(c.id, case when l.kind = 'collecte' then 'Parti du point relais vers la gare' when l.relay_id is null then 'Remis au coursier : livraison en cours' else 'Remis au coursier : en route vers le point relais' end);
  perform public.notif_send(l.courier_id, 'mission:' || l.id, 'Colis en main', c.ref || ' : vous en êtes responsable jusqu''à la remise', '/colis/coursier');
  perform public.notif_send(c.sender_id, 'coursier:' || l.id, case l.kind when 'collecte' then 'Colis en route vers la gare' else 'Livraison en cours' end, c.ref, '/colis');
end;
$$;

create or replace function public.colis_receive(p_departure uuid, p_ref text, p_weight numeric) returns void
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels; d public.bus_departures; l public.colis_legs;
begin
  if not public.bus_can_run(p_departure) then raise exception 'Réservé à la compagnie ou au chauffeur du départ'; end if;
  select * into d from public.bus_departures where id = p_departure;
  if d.status <> 'programme' then raise exception 'Le départ n''accepte plus de colis'; end if;
  select * into c from public.colis_parcels where ref = upper(trim(p_ref)) for update;
  if not found or c.departure_id <> p_departure then raise exception 'Colis inconnu pour ce départ'; end if;
  if c.status <> 'enregistre' then raise exception 'Colis déjà réceptionné ou annulé'; end if;
  if c.place = 'relais_depart' then raise exception 'Ce colis est encore au point relais'; end if;
  if p_weight is null or p_weight <= 0 or p_weight > 30 then raise exception 'Poids vérifié de 0,1 à 30 kg'; end if;
  if p_weight > c.weight_kg * 1.3 then
    raise exception 'Écart de poids supérieur à 30 %% (déclaré % kg) : colis refusé, l''expéditeur doit refaire un envoi', c.weight_kg;
  end if;
  select * into l from public.colis_legs where parcel_id = c.id and kind = 'collecte' and status in ('attente', 'disponible', 'prise', 'recupere');
  if l.status = 'recupere' then
    if l.courier_id = auth.uid() then raise exception 'Un autre agent doit réceptionner un colis que vous avez transporté'; end if;
    perform public.colis_pay_courier(l.id, 'terminee');
  elsif l.id is not null then perform public.colis_drop_leg(l.id);   -- l'expéditeur est venu lui-même
  end if;
  update public.colis_parcels set status = 'depose', place = 'gare_depart', holder_id = null, verified_weight_kg = p_weight, updated_at = now() where id = c.id;
  perform public.colis_event(c.id, 'depose', auth.uid(), 'Déposé en gare et contrôlé (' || p_weight || ' kg)');
end;
$$;
create or replace function public.colis_deliver(p_departure uuid, p_ref text, p_otp text) returns int
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels; l public.colis_legs;
begin
  if not public.bus_can_run(p_departure) then raise exception 'Réservé à la compagnie ou au chauffeur du départ'; end if;
  select * into c from public.colis_parcels where ref = upper(trim(p_ref)) for update;
  if not found or c.departure_id <> p_departure then raise exception 'Colis inconnu pour ce départ'; end if;
  if c.status <> 'arrive' then raise exception 'Colis pas encore arrivé ou déjà remis'; end if;
  if c.place <> 'gare_arrivee' then raise exception 'Ce colis n''est plus en gare : il est chez le coursier ou au point relais'; end if;
  if c.otp <> trim(coalesce(p_otp, '')) then raise exception 'Code de retrait incorrect'; end if;
  select * into l from public.colis_legs where parcel_id = c.id and kind = 'livraison' and status in ('attente', 'disponible', 'prise');
  if l.id is not null then perform public.colis_drop_leg(l.id); end if;   -- le destinataire est venu lui-même
  return public.colis_finish(c.id, 'Remis au destinataire contre son code');
end;
$$;
-- Contrôle à la descente de l'autocar : état et rangement, ou colis manquant.
create or replace function public.colis_check_arrival(p_departure uuid, p_ref text, p_state text, p_shelf text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels;
begin
  if not public.bus_can_run(p_departure) then raise exception 'Réservé à la compagnie ou au chauffeur du départ'; end if;
  if p_state is null or p_state not in ('bon', 'abime', 'manquant') then raise exception 'Indiquez l''état du colis'; end if;
  select * into c from public.colis_parcels where ref = upper(trim(p_ref)) for update;
  if not found or c.departure_id <> p_departure then raise exception 'Colis inconnu pour ce départ : il est peut-être dans le mauvais autocar'; end if;
  if c.status <> 'arrive' or c.place <> 'gare_arrivee' then raise exception 'Colis pas encore arrivé ou déjà remis'; end if;
  update public.colis_parcels set arrival_state = p_state, shelf = case when p_state <> 'manquant' then nullif(left(trim(coalesce(p_shelf, '')), 20), '') end, updated_at = now() where id = c.id;
  if p_state is distinct from c.arrival_state then
    perform public.colis_note(c.id, case p_state when 'bon' then 'Contrôlé à l''arrivée : bon état' when 'abime' then 'Contrôlé à l''arrivée : colis abîmé' else 'Colis non trouvé à l''arrivée : recherche en cours' end);
    if p_state <> 'bon' then
      perform public.notif_team('colis-etat:' || c.id, case p_state when 'abime' then 'Colis abîmé à l''arrivée' else 'Colis manquant à l''arrivée' end, c.ref);
      perform public.notif_send(c.sender_id, 'colis-etat:' || c.id, case p_state when 'abime' then 'Votre colis est arrivé abîmé' else 'Votre colis est recherché' end, c.ref || '. Vous pouvez ouvrir une réclamation', '/colis');
    end if;
  end if;
end;
$$;
-- Le coursier rapporte un colis non livré : il est payé, le retrait se fait en gare.
create or replace function public.colis_take_back(p_leg uuid, p_shelf text) returns void
language plpgsql security definer set search_path = public as $$
declare l public.colis_legs; c public.colis_parcels;
begin
  select * into l from public.colis_legs where id = p_leg for update;
  select * into c from public.colis_parcels where id = l.parcel_id for update;
  if l.id is null or l.kind <> 'livraison' or not public.bus_can_run(c.departure_id) then raise exception 'Colis introuvable'; end if;
  if l.status <> 'retour' or l.courier_id = auth.uid() then raise exception 'Ce colis n''est pas en retour'; end if;
  perform public.colis_pay_courier(p_leg, 'echouee');
  update public.colis_parcels set place = 'gare_arrivee', holder_id = null, delivery_mode = 'gare', shelf = nullif(left(trim(coalesce(p_shelf, '')), 20), ''), updated_at = now() where id = c.id;
  perform public.colis_note(c.id, 'De retour en gare : à retirer avec le code');
  perform public.notif_send(c.sender_id, 'coursier:' || l.id, 'Colis de retour en gare : à retirer avec le code', c.ref, '/colis');
end;
$$;
-- Colis annulé après prise en charge : rendu à l'expéditeur contre son code de retrait.
create or replace function public.colis_give_back(p_ref text, p_otp text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels;
begin
  select * into c from public.colis_parcels where ref = upper(trim(p_ref)) for update;
  if c.id is null or c.status <> 'annule' or c.place in ('expediteur', 'autocar') or not (c.holder_id is not distinct from auth.uid() or (c.place = 'gare_depart' and public.bus_can_run(c.departure_id))) then raise exception 'Aucun colis à rendre avec ce code'; end if;
  if c.otp <> trim(coalesce(p_otp, '')) then raise exception 'Code de retrait incorrect'; end if;
  update public.colis_parcels set place = 'expediteur', holder_id = null, updated_at = now() where id = c.id;
  perform public.colis_note(c.id, 'Rendu à l''expéditeur');
end;
$$;
drop function public.colis_manifest(uuid);
create function public.colis_manifest(p_departure uuid)
returns table (ref text, recipient_name text, recipient_phone text, weight_kg numeric, size colis_size, service colis_service, status colis_status, id uuid, place text, pickup_mode text, delivery_mode text, arrival_state text, shelf text,
               leg_id uuid, leg_kind text, leg_status text, leg_zone text, courier text)
language sql stable security definer set search_path = public as $$
  select p.ref, p.recipient_name, p.recipient_phone, coalesce(p.verified_weight_kg, p.weight_kg), p.size, p.service, p.status, p.id, p.place, p.pickup_mode, p.delivery_mode, p.arrival_state, p.shelf,
         l.id, l.kind, l.status, l.zone, split_part(k.full_name, ' ', 1)
  from public.colis_parcels p
  left join public.colis_legs l on l.parcel_id = p.id and l.status in ('attente', 'disponible', 'prise', 'recupere', 'retour') and l.kind = case when p.status = 'enregistre' then 'collecte' else 'livraison' end
  left join public.profiles k on k.id = l.courier_id
  where p.departure_id = p_departure and (p.status <> 'annule' or p.place = 'gare_depart') and (public.bus_can_run(p_departure) or public.is_staff())
  order by p.created_at
$$;

-- ========================= RÉCLAMATIONS : dès que le colis a quitté l'expéditeur =========================
create or replace function public.colis_open_claim(p_parcel uuid, p_kind colis_claim_kind, p_description text) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.colis_parcels; v_id uuid;
begin
  select * into c from public.colis_parcels where id = p_parcel;
  if not found or c.sender_id is distinct from auth.uid() then raise exception 'Colis introuvable'; end if;
  if c.place = 'expediteur' then raise exception 'Pas de réclamation possible : colis non pris en charge'; end if;
  if c.status = 'livre' and p_kind in ('perdu', 'retard') then raise exception 'Colis déjà livré : seul un dommage ou une altération peut être signalé'; end if;
  if c.status <> 'livre' and p_kind in ('endommage', 'altere') and c.arrival_state is distinct from 'abime' then raise exception 'Dommage ou altération : possible à la livraison'; end if;
  insert into public.colis_claims (parcel_id, claimant_id, kind, description) values (p_parcel, auth.uid(), p_kind, trim(p_description))
  returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Une réclamation de ce type existe déjà pour ce colis';
end;
$$;

-- ========================= PHOTOS =========================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('colis', 'colis', false, 5242880, array['image/jpeg', 'image/png', 'image/webp']);
-- Personne concernée par ce colis : expéditeur, détenteur, coursier en mission, gare, équipe.
create or replace function public.colis_involved(p_parcel uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (select 1 from public.colis_parcels c where c.id = p_parcel and (auth.uid() in (c.sender_id, c.holder_id) or public.is_staff() or public.bus_can_run(c.departure_id)
    or exists (select 1 from public.colis_legs l where l.parcel_id = c.id and l.courier_id = auth.uid() and l.status in ('prise', 'recupere', 'retour'))))
$$;
create or replace function public.colis_can_photo(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if p_name !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp)$' then return false; end if;
  return public.colis_involved(split_part(p_name, '/', 1)::uuid) and exists (select 1 from public.profiles where id = auth.uid() and status = 'actif')
    and (select count(*) from storage.objects o where o.bucket_id = 'colis' and split_part(o.name, '/', 1) = split_part(p_name, '/', 1)) < 12;
end;
$$;
create or replace function public.colis_can_see_photo(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin return p_name ~ '^[0-9a-f-]{36}/' and public.colis_involved(split_part(p_name, '/', 1)::uuid); end;
$$;
create policy colis_photo_upload on storage.objects for insert to authenticated with check (bucket_id = 'colis' and (select public.colis_can_photo(name)));
create policy colis_photo_read on storage.objects for select to authenticated using (bucket_id = 'colis' and (select public.colis_can_see_photo(name)));
create or replace function public.colis_photo_add(p_parcel uuid, p_path text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.colis_involved(p_parcel) then raise exception 'Colis introuvable'; end if;
  if split_part(coalesce(p_path, ''), '/', 1) <> p_parcel::text or not exists (select 1 from storage.objects where bucket_id = 'colis' and name = p_path) then raise exception 'Photo introuvable : recommencez l''envoi'; end if;
  insert into public.colis_photos (parcel_id, path, by_id, place) select p_parcel, p_path, auth.uid(), place from public.colis_parcels where id = p_parcel;
exception when unique_violation then raise exception 'Photo déjà enregistrée';
end;
$$;
create or replace function public.colis_photo_list(p_parcel uuid) returns table (id uuid, path text, place text, created_at timestamptz)
language sql stable security definer set search_path = public as $$ select f.id, f.path, f.place, f.created_at from public.colis_photos f where f.parcel_id = p_parcel and public.colis_involved(p_parcel) order by f.created_at $$;

-- Notification d'arrivée : le texte dépend du mode de livraison (le reste de la fonction du lot 12 ne change pas).
do $$
declare v_def text := pg_get_functiondef('public.notif_on_change()'::regprocedure); a text := 'when ''arrive'' then ''Colis arrivé : à retirer avec le code''';
begin
  if strpos(v_def, a) = 0 then raise exception 'notif_on_change a changé : adapter le lot 16'; end if;
  execute replace(v_def, a, 'when ''arrive'' then case new.delivery_mode when ''gare'' then ''Colis arrivé : à retirer avec le code'' else ''Colis arrivé en gare : livraison à venir'' end');
end $$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'colis\_%' and p.proname <> 'colis_track' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('colis_tier_cap', 'colis_calc', 'colis_event', 'colis_refund', 'colis_on_departure', 'colis_slot', 'colis_leg_fee', 'colis_courier_net', 'colis_note', 'colis_relay_ok', 'colis_courier_check', 'colis_offer', 'colis_unoffer',
      'colis_pay_courier', 'colis_pay_relay', 'colis_drop_leg', 'colis_leg_build', 'colis_load', 'colis_finish', 'colis_involved') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;
