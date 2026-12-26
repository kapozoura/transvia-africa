-- Lot 18 (2/2) — Fret complet : offres de plusieurs transporteurs, planning et retour chargé, flotte de camions et chauffeurs
-- salariés, compte entreprise, photos, notes, litiges, relevés.
-- Hypothèses à valider : offre entre 70 et 130 % du prix indicatif ; client débité au choix de l'offre ; un camion est libre 1 jour
-- par tranche de 400 km après l'enlèvement ; annulation gratuite si le transporteur a manqué la date, remboursement automatique
-- 3 jours après ; mission d'une flotte payée à la flotte, jamais au chauffeur salarié ; argent gardé si le client a un litige ouvert.

insert into public.role_catalog (role, label, required_docs, sort_order) values
  ('flotte_fret', 'Entreprise de transport Fret (flotte)', array['Registre de commerce', 'Licence de transport'], 10),
  ('chauffeur_fret_salarie', 'Chauffeur Fret salarié', array['Permis C'], 11);

-- ========================= STRUCTURE =========================
create table public.fret_fleets (
  owner_id uuid primary key references public.profiles(id),
  name text not null,
  created_at timestamptz not null default now()
);
create table public.fret_drivers (                      -- chauffeurs d'une flotte
  fleet_id uuid not null references public.profiles(id),
  driver_id uuid not null references public.profiles(id),
  status text not null default 'proposee' check (status in ('proposee', 'active', 'refusee', 'terminee')),
  updated_at timestamptz not null default now(),
  primary key (fleet_id, driver_id)
);
create index fret_drivers_driver_idx on public.fret_drivers (driver_id);
create table public.fret_companies (                    -- entreprise expéditrice : payée par le Wallet de son propriétaire
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references public.profiles(id),
  name text not null,
  rccm text,
  created_at timestamptz not null default now()
);
create table public.fret_company_members (
  company_id uuid not null references public.fret_companies(id),
  profile_id uuid not null references public.profiles(id),
  monthly_cap_fcfa bigint not null check (monthly_cap_fcfa between 0 and 1000000000),
  status text not null default 'invite' check (status in ('invite', 'actif', 'retire')),
  updated_at timestamptz not null default now(),
  primary key (company_id, profile_id)
);
create index fret_company_members_profile_idx on public.fret_company_members (profile_id);

alter table public.fret_trucks add column paused boolean not null default false;
create index fret_trucks_owner_idx on public.fret_trucks (owner_id);
alter table public.fret_missions
  add column payer_id uuid references public.profiles(id), add column carrier_id uuid references public.profiles(id), add column company_id uuid references public.fret_companies(id),
  add column offers_mode boolean not null default false, add column paid boolean not null default true, add column paid_at timestamptz, add column quote_fcfa int,
  add column held boolean not null default false,       -- livrée, mais argent gardé : litige du client
  add column accepted_at timestamptz, add column ended_at timestamptz, add column end_reason text;
update public.fret_missions set payer_id = shipper_id, carrier_id = driver_id, quote_fcfa = price_fcfa, paid_at = created_at, ended_at = case when status in ('livree', 'annulee') then updated_at end;
alter table public.fret_missions alter column payer_id set not null, alter column quote_fcfa set not null;
create index fret_carrier_idx on public.fret_missions (carrier_id, ended_at);
create index fret_payer_idx on public.fret_missions (payer_id, paid_at);
create index fret_truck_idx on public.fret_missions (truck_id) where status in ('acceptee', 'en_cours');
create index fret_company_idx on public.fret_missions (company_id, shipper_id) where company_id is not null;

create table public.fret_offers (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.fret_missions(id),
  carrier_id uuid not null references public.profiles(id),
  truck_id uuid not null references public.fret_trucks(id),
  driver_id uuid not null references public.profiles(id),
  price_fcfa int not null check (price_fcfa > 0),
  note text,
  status text not null default 'envoyee' check (status in ('envoyee', 'choisie', 'refusee', 'retiree')),
  updated_at timestamptz not null default now(),
  unique (mission_id, carrier_id)
);
create index fret_offers_carrier_idx on public.fret_offers (carrier_id);
create table public.fret_drops (                        -- désistements et enlèvements manqués
  id bigint generated always as identity primary key,
  mission_id uuid not null references public.fret_missions(id),
  carrier_id uuid not null references public.profiles(id),
  driver_id uuid references public.profiles(id),
  missed boolean not null default false,
  created_at timestamptz not null default now()
);
create index fret_drops_idx on public.fret_drops (carrier_id, created_at);
create table public.fret_photos (
  id uuid primary key default gen_random_uuid(),
  mission_id uuid not null references public.fret_missions(id),
  path text not null unique,
  by_id uuid not null references public.profiles(id),
  step fret_status not null,
  created_at timestamptz not null default now()
);
create index fret_photos_idx on public.fret_photos (mission_id);
create table public.fret_ratings (
  mission_id uuid not null references public.fret_missions(id),
  by_shipper boolean not null,                          -- vrai : le client note le transporteur
  rater_id uuid not null references public.profiles(id),
  target_id uuid not null references public.profiles(id),
  driver_id uuid references public.profiles(id),
  stars int not null check (stars between 1 and 5),
  comment text,
  created_at timestamptz not null default now(),
  primary key (mission_id, by_shipper)
);
create index fret_ratings_idx on public.fret_ratings (target_id, by_shipper);
create table public.fret_claims (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique,
  mission_id uuid not null references public.fret_missions(id),
  by_shipper boolean not null,
  claimant_id uuid not null references public.profiles(id),
  kind text not null check (kind in ('absent', 'retard', 'dommage', 'perte', 'refus', 'poids', 'comportement', 'autre')),
  description text not null,
  status text not null default 'ouvert' check (status in ('ouvert', 'accepte', 'rejete')),
  refund_fcfa int not null default 0,
  charged_fcfa int not null default 0,
  decision_note text,
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create unique index fret_claims_open_idx on public.fret_claims (mission_id, by_shipper) where status = 'ouvert';
create index fret_claims_mission_idx on public.fret_claims (mission_id);

do $$
declare t text;
begin
  foreach t in array array['fret_fleets', 'fret_drivers', 'fret_companies', 'fret_company_members', 'fret_offers', 'fret_drops', 'fret_photos', 'fret_ratings', 'fret_claims'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;
grant select on public.fret_claims to authenticated;
create policy fret_claims_select on public.fret_claims for select to authenticated using (claimant_id = auth.uid() or public.is_staff());
grant select (payer_id, carrier_id, company_id, offers_mode, paid, held, accepted_at, ended_at) on public.fret_missions to authenticated;
-- Le chauffeur salarié ne lit pas les montants : il passe par fret_jobs().
drop policy fret_missions_select on public.fret_missions;
create policy fret_missions_select on public.fret_missions for select to authenticated using (auth.uid() in (shipper_id, payer_id, carrier_id) or public.is_staff());
drop policy fret_events_select on public.fret_events;
create policy fret_events_select on public.fret_events for select to authenticated using (exists (select 1 from public.fret_missions m where m.id = mission_id));

-- ========================= QUI PEUT TRANSPORTER QUOI =========================
create or replace function public.fret_has_role(p_uid uuid, p_role text) returns boolean
language sql stable security definer set search_path = public as $$ select exists (select 1 from public.profile_roles where profile_id = p_uid and role::text = p_role and status = 'actif') $$;
create or replace function public.fret_home(p_uid uuid) returns text
language sql stable security definer set search_path = public as $$ select case when public.fret_has_role(p_uid, 'flotte_fret') then '/fret/flotte' else '/fret/chauffeur' end $$;
create or replace function public.fret_carrier_name(p_uid uuid) returns text
language sql stable security definer set search_path = public as $$ select coalesce((select name from public.fret_fleets where owner_id = p_uid and public.fret_has_role(p_uid, 'flotte_fret')), (select nullif(split_part(full_name, ' ', 1), '') from public.profiles where id = p_uid), 'Transporteur') $$;
-- Motif du refus, ou null. Un rôle actif dont les papiers sont en règle suffit.
create or replace function public.fret_role_error(p_uid uuid, p_roles text[], p_missing text) returns text
language plpgsql stable security definer set search_path = public as $$
declare r record; v_bad text;
begin
  if not exists (select 1 from public.profiles where id = p_uid and status = 'actif') then return 'Compte bloqué'; end if;
  for r in select role::text as role, public.doc_blocked(p_uid, 'role', role::text) as bad from public.profile_roles where profile_id = p_uid and status = 'actif' and role::text = any (p_roles) loop
    if r.bad is null then return null; end if;
    v_bad := 'Document expiré ou refusé : ' || array_to_string(r.bad, ', ') || '. Renouvelez-le pour continuer';
  end loop;
  return coalesce(v_bad, p_missing);
end;
$$;
create or replace function public.fret_truck_error(p_carrier uuid, p_truck uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare t public.fret_trucks; v_bad text[];
begin
  select * into t from public.fret_trucks where id = p_truck and owner_id = p_carrier;
  if not found or not t.approved then return 'Camion introuvable ou non approuvé par Transvia'; end if;
  if t.paused then return 'Ce camion est immobilisé'; end if;
  v_bad := public.doc_blocked(p_carrier, 'vehicule', p_truck::text);
  if v_bad is not null then return 'Document expiré ou refusé : ' || array_to_string(v_bad, ', ') || '. Renouvelez-le pour continuer'; end if;
  return null;
end;
$$;
create or replace function public.fret_drive_error(p_carrier uuid, p_driver uuid, p_truck uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v text;
begin
  v := public.fret_role_error(p_carrier, array['chauffeur_fret', 'flotte_fret'], 'Rôle Chauffeur Fret ou Entreprise de transport Fret non activé');
  if v is not null then return v; end if;
  v := public.fret_truck_error(p_carrier, p_truck);
  if v is not null then return v; end if;
  if p_driver <> p_carrier and not (public.fret_has_role(p_carrier, 'flotte_fret') and exists (select 1 from public.fret_drivers where fleet_id = p_carrier and driver_id = p_driver and status = 'active')) then
    return 'Ce chauffeur ne fait pas partie de votre flotte';
  end if;
  v := public.fret_role_error(p_driver, array['chauffeur_fret', 'chauffeur_fret_salarie'], case when p_driver = p_carrier then 'Vous n''avez pas de rôle de chauffeur : choisissez un chauffeur de votre flotte' else 'Le rôle de ce chauffeur n''est plus actif' end);
  if v is not null then return case when p_driver = p_carrier then v else 'Chauffeur : ' || v end; end if;
  return null;
end;
$$;

-- ========================= PLANNING =========================
create or replace function public.fret_days(p_km int) returns int
language sql immutable set search_path = public as $$ select greatest(1, ceil(p_km / 400.0))::int $$;
create or replace function public.fret_gap(p_from text, p_to text) returns int
language sql stable security definer set search_path = public as $$ select case when p_from = p_to then 0 else public.fret_days(public.carpool_distance(p_from, p_to)) end $$;
-- Ce camion (et ce chauffeur) peuvent-ils prendre ce chargement ? Même trajet, même jour : on partage la place. Sinon les trajets s'enchaînent.
create or replace function public.fret_slot_error(p_truck uuid, p_driver uuid, p_origin text, p_destination text, p_date date, p_km int, p_volume numeric, p_weight int, p_skip uuid default null) returns text
language plpgsql stable security definer set search_path = public as $$
declare t public.fret_trucks; r public.fret_missions; v_vol numeric := 0; v_kg bigint := 0; v_free date;
begin
  select * into t from public.fret_trucks where id = p_truck;
  for r in select * from public.fret_missions m where m.status in ('acceptee', 'en_cours') and (m.truck_id = p_truck or m.driver_id = p_driver) and m.id is distinct from p_skip loop
    if r.truck_id = p_truck and r.origin = p_origin and r.destination = p_destination and r.pickup_date = p_date then
      if r.status = 'en_cours' then return 'Ce camion est déjà parti pour ce trajet'; end if;
      if p_driver is not null and r.driver_id <> p_driver then return 'Ce camion fait déjà ce trajet avec un autre chauffeur'; end if;
      v_vol := v_vol + r.volume_m3; v_kg := v_kg + r.weight_kg;
    else
      v_free := r.pickup_date + public.fret_days(r.km);
      if r.status = 'en_cours' then v_free := greatest(v_free, public.doc_today()); end if;
      if not (p_date >= v_free + public.fret_gap(r.destination, p_origin) or r.pickup_date >= p_date + public.fret_days(p_km) + public.fret_gap(p_destination, r.origin)) then
        return case when r.truck_id = p_truck then 'Ce camion' else 'Ce chauffeur' end || ' est déjà engagé : ' || r.origin || ' → ' || r.destination || ' le ' || to_char(r.pickup_date, 'DD/MM');
      end if;
    end if;
  end loop;
  if v_vol + p_volume > t.volume_m3 then return 'Volume insuffisant : il reste ' || replace((t.volume_m3 - v_vol)::text, '.', ',') || ' m³'; end if;
  if v_kg + p_weight > t.payload_kg then return 'Charge utile insuffisante : il reste ' || (t.payload_kg - v_kg) || ' kg'; end if;
  return null;
end;
$$;

-- ========================= ARGENT =========================
drop function public.fret_settle(uuid, int, fret_status, text);
create function public.fret_settle(p_mission uuid, p_refund int, p_status fret_status, p_note text, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v_ret int := 0; v_comm int := 0; v_net int := 0;
begin
  select * into m from public.fret_missions where id = p_mission for update;
  if not m.paid then p_refund := 0;
  else
    if m.carrier_id is null then p_refund := m.price_fcfa; end if;
    if p_refund > 0 then perform public.wallet_post(m.payer_id, p_refund, 'remboursement', 'Remboursement fret ' || m.ref, auth.uid()); end if;
    v_ret := m.price_fcfa - p_refund;
    if v_ret > 0 then
      v_comm := round(v_ret * 0.08); v_net := v_ret - v_comm;
      perform public.wallet_post(m.carrier_id, v_net, 'revenu', 'Fret ' || m.ref, auth.uid());
    end if;
  end if;
  update public.fret_offers set status = 'refusee', updated_at = now() where mission_id = p_mission and status = 'envoyee';
  update public.fret_missions set status = p_status, refunded_fcfa = p_refund, driver_net_fcfa = v_net, commission_fcfa = v_comm, held = false, end_reason = p_reason,
         ended_at = coalesce(ended_at, now()), updated_at = now() where id = p_mission;
  if m.status <> p_status then perform public.fret_event(p_mission, p_status, auth.uid(), p_note); end if;
end;
$$;
create or replace function public.fret_open_claim(p_mission uuid, p_by_shipper boolean default null) returns boolean
language sql stable security definer set search_path = public as $$ select exists (select 1 from public.fret_claims where mission_id = p_mission and status = 'ouvert' and (p_by_shipper is null or by_shipper = p_by_shipper)) $$;
-- Ce que le client récupère s'il annule maintenant ; null si c'est impossible.
create or replace function public.fret_refund_now(m public.fret_missions) returns int
language sql stable security definer set search_path = public as $$
  select case when m.status = 'disponible' then case when m.paid then m.price_fcfa else 0 end
              when m.status = 'acceptee' then case when m.pickup_date < public.doc_today() then m.price_fcfa else m.price_fcfa - round(m.price_fcfa * 0.10)::int end end
$$;

create or replace function public.fret_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  for r in select id, price_fcfa, paid from public.fret_missions where status = 'disponible' and pickup_date < public.doc_today() for update skip locked loop
    perform public.fret_settle(r.id, r.price_fcfa, 'annulee', 'Aucun chauffeur avant la date d''enlèvement' || case when r.paid then ' : remboursé' else '' end, 'expiree');
    n := n + 1;
  end loop;
  -- Le transporteur n'est jamais venu : remboursement 3 jours après la date, sauf litige à trancher.
  for r in select id, price_fcfa, carrier_id, driver_id from public.fret_missions m where status = 'acceptee' and pickup_date < public.doc_today() - 2 and not public.fret_open_claim(m.id) for update skip locked loop
    insert into public.fret_drops (mission_id, carrier_id, driver_id, missed) values (r.id, r.carrier_id, r.driver_id, true);
    perform public.fret_settle(r.id, r.price_fcfa, 'annulee', 'Marchandise jamais enlevée : remboursé', 'manquee');
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- ========================= COMPTE ENTREPRISE =========================
create or replace function public.fret_company_save(p_name text, p_rccm text default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Connexion requise'; end if;
  if length(trim(coalesce(p_name, ''))) not between 2 and 80 then raise exception 'Nom de l''entreprise : 2 à 80 caractères'; end if;
  insert into public.fret_companies (owner_id, name, rccm) values (auth.uid(), trim(p_name), nullif(left(trim(coalesce(p_rccm, '')), 40), ''))
  on conflict (owner_id) do update set name = excluded.name, rccm = excluded.rccm;
end;
$$;
create or replace function public.fret_company_invite(p_email text, p_cap bigint) returns void
language plpgsql security definer set search_path = public as $$
declare c public.fret_companies; v_who uuid;
begin
  select * into c from public.fret_companies where owner_id = auth.uid();
  if not found then raise exception 'Enregistrez d''abord votre entreprise'; end if;
  if p_cap is null or p_cap not between 0 and 1000000000 then raise exception 'Indiquez un plafond mensuel en FCFA'; end if;
  select u.id into v_who from auth.users u join public.profiles p on p.id = u.id and p.status = 'actif' where lower(u.email) = lower(trim(p_email));
  if v_who is null then raise exception 'Aucun compte Transvia avec cet e-mail : la personne doit d''abord s''inscrire'; end if;
  if v_who = auth.uid() then raise exception 'Vous gérez déjà cette entreprise'; end if;
  if (select count(*) from public.fret_company_members where company_id = c.id and status <> 'retire') >= 50 then raise exception 'Cinquante collaborateurs maximum'; end if;
  insert into public.fret_company_members (company_id, profile_id, monthly_cap_fcfa) values (c.id, v_who, p_cap)
  on conflict (company_id, profile_id) do update set status = 'invite', monthly_cap_fcfa = excluded.monthly_cap_fcfa, updated_at = now() where fret_company_members.status = 'retire';
  if not found then raise exception 'Cette personne est déjà invitée'; end if;
  perform public.notif_send(v_who, 'entreprise:' || c.id, c.name || ' vous invite', 'Expédier du fret payé par l''entreprise', '/fret/entreprise');
end;
$$;
create or replace function public.fret_company_answer(p_company uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.fret_company_members set status = case when p_accept then 'actif' else 'retire' end, updated_at = now() where company_id = p_company and profile_id = auth.uid() and status = 'invite';
  if not found then raise exception 'Invitation introuvable ou déjà traitée'; end if;
  perform public.notif_send((select owner_id from public.fret_companies where id = p_company), 'membre:' || auth.uid(), case when p_accept then 'Invitation acceptée' else 'Invitation refusée' end, (select full_name from public.profiles where id = auth.uid()), '/fret/entreprise');
end;
$$;
create or replace function public.fret_company_cap(p_profile uuid, p_cap bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_cap is null or p_cap not between 0 and 1000000000 then raise exception 'Indiquez un plafond mensuel en FCFA'; end if;
  update public.fret_company_members m set monthly_cap_fcfa = p_cap, updated_at = now() from public.fret_companies c where c.id = m.company_id and c.owner_id = auth.uid() and m.profile_id = p_profile and m.status <> 'retire';
  if not found then raise exception 'Collaborateur introuvable'; end if;
end;
$$;
-- Le propriétaire retire un collaborateur, ou le collaborateur quitte l'entreprise. Ses expéditions en cours continuent.
create or replace function public.fret_company_remove(p_company uuid, p_profile uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.fret_company_members m set status = 'retire', updated_at = now() from public.fret_companies c where c.id = p_company and m.company_id = c.id and m.profile_id = p_profile and auth.uid() in (c.owner_id, m.profile_id) and m.status <> 'retire';
  if not found then raise exception 'Collaborateur introuvable'; end if;
end;
$$;
create or replace function public.fret_company_spent(p_company uuid, p_profile uuid) returns bigint
language sql stable security definer set search_path = public as $$
  select coalesce(sum(price_fcfa - refunded_fcfa), 0) from public.fret_missions where company_id = p_company and shipper_id = p_profile and paid
    and date_trunc('month', paid_at at time zone 'Africa/Abidjan') = date_trunc('month', now() at time zone 'Africa/Abidjan')
$$;
create or replace function public.fret_my_companies() returns table (id uuid, name text, rccm text, mine boolean, status text, cap_fcfa bigint, spent_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select c.id, c.name, c.rccm, c.owner_id = auth.uid(), coalesce(m.status, 'actif'), m.monthly_cap_fcfa, public.fret_company_spent(c.id, auth.uid())
  from public.fret_companies c left join public.fret_company_members m on m.company_id = c.id and m.profile_id = auth.uid()
  where c.owner_id = auth.uid() or m.status in ('invite', 'actif') order by c.owner_id = auth.uid() desc, c.name
$$;
create or replace function public.fret_company_people() returns table (profile_id uuid, full_name text, email text, status text, cap_fcfa bigint, spent_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select m.profile_id, p.full_name, u.email::text, m.status, m.monthly_cap_fcfa, public.fret_company_spent(c.id, m.profile_id)
  from public.fret_companies c join public.fret_company_members m on m.company_id = c.id and m.status <> 'retire' join public.profiles p on p.id = m.profile_id join auth.users u on u.id = p.id
  where c.owner_id = auth.uid() order by p.full_name
$$;
-- Débite le bon Wallet et renvoie le payeur.
create or replace function public.fret_charge(p_company uuid, p_shipper uuid, p_amount int, p_label text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_payer uuid := p_shipper; m public.fret_company_members; c public.fret_companies; v_bal bigint; v_spent bigint;
begin
  if p_company is not null then
    select * into c from public.fret_companies where id = p_company;
    v_payer := c.owner_id;
    if v_payer is distinct from p_shipper then
      select * into m from public.fret_company_members where company_id = p_company and profile_id = p_shipper and status = 'actif' for update;
      if not found then raise exception 'Vous ne faites pas partie de cette entreprise'; end if;
      if not exists (select 1 from public.profiles where id = v_payer and status = 'actif') then raise exception 'Le compte de l''entreprise est bloqué'; end if;
      v_spent := public.fret_company_spent(p_company, p_shipper);
      if v_spent + p_amount > m.monthly_cap_fcfa then raise exception 'Plafond mensuel dépassé : il vous reste % FCFA ce mois-ci', greatest(m.monthly_cap_fcfa - v_spent, 0); end if;
    end if;
  end if;
  select balance_fcfa into v_bal from public.wallets where profile_id = v_payer;
  if v_bal is null or v_bal < p_amount then raise exception '%', case when v_payer = p_shipper then 'Solde Wallet insuffisant : il faut ' || p_amount || ' FCFA' else 'Solde Wallet de l''entreprise insuffisant : prévenez son responsable' end; end if;
  perform public.wallet_post(v_payer, -p_amount, 'paiement', p_label, auth.uid());
  return v_payer;
end;
$$;

-- ========================= CLIENT =========================
drop function public.fret_create(text, text, text, text, date, fret_cargo_type, fret_truck_type, text, int, numeric, text, text);
-- p_offers : les transporteurs proposent leur prix, le client paie en choisissant. Sinon prix fixe payé tout de suite, premier chauffeur qui accepte.
create function public.fret_create(
  p_origin text, p_destination text, p_pickup_address text, p_delivery_address text, p_pickup_date date,
  p_cargo fret_cargo_type, p_truck_type fret_truck_type, p_description text, p_weight int, p_volume numeric,
  p_recipient_name text, p_recipient_phone text, p_company uuid default null, p_offers boolean default false
) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_km int; v_price int; v_phone text; v_ref text; v_id uuid; v_payer uuid := auth.uid(); v_offers boolean := coalesce(p_offers, false);
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  perform public.fret_sweep();
  v_km := public.carpool_distance(p_origin, p_destination);
  if v_km is null then raise exception 'Liaison non disponible'; end if;
  if p_weight is null or p_weight < 500 then raise exception 'Fret à partir de 500 kg (jusqu''à 30 kg : Transvia Colis)'; end if;
  if p_weight > 60000 then raise exception 'Poids de 60 tonnes maximum par demande'; end if;
  if p_volume is null or p_volume <= 0 or p_volume > 200 then raise exception 'Volume de 0,1 à 200 m³'; end if;
  if p_pickup_date is null or p_pickup_date < public.doc_today() then raise exception 'Date d''enlèvement passée'; end if;
  if p_pickup_date > public.doc_today() + 90 then raise exception 'Enlèvement au plus tard dans 90 jours'; end if;
  if length(trim(coalesce(p_pickup_address, ''))) < 3 or length(trim(coalesce(p_delivery_address, ''))) < 3 or length(trim(coalesce(p_description, ''))) < 3 then raise exception 'Adresses et nature de la marchandise obligatoires'; end if;
  v_phone := regexp_replace(coalesce(p_recipient_phone, ''), '[ .-]', '', 'g');
  if v_phone !~ '^(\+225|00225)?[0-9]{10}$' then raise exception 'Téléphone du destinataire invalide (10 chiffres)'; end if;
  v_price := public.fret_price(v_km, p_weight, p_truck_type);
  v_ref := 'TVF-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  if v_offers then
    if (select count(*) from public.fret_missions where shipper_id = v_uid and status = 'disponible' and not paid) >= 10 then raise exception 'Dix demandes d''offres ouvertes maximum'; end if;
    if p_company is not null then
      select owner_id into v_payer from public.fret_companies c where c.id = p_company and (c.owner_id = v_uid or exists (select 1 from public.fret_company_members m where m.company_id = c.id and m.profile_id = v_uid and m.status = 'actif'));
      if v_payer is null then raise exception 'Vous ne faites pas partie de cette entreprise'; end if;
    end if;
  else
    v_payer := public.fret_charge(p_company, v_uid, v_price, 'Fret ' || p_origin || ' → ' || p_destination || ' (' || v_ref || ')');
  end if;
  insert into public.fret_missions (ref, shipper_id, payer_id, company_id, origin, destination, pickup_address, delivery_address, pickup_date, cargo_type,
    truck_type, description, weight_kg, volume_m3, recipient_name, recipient_phone, km, price_fcfa, quote_fcfa, offers_mode, paid, paid_at, otp)
  values (v_ref, v_uid, v_payer, p_company, p_origin, p_destination, trim(p_pickup_address), trim(p_delivery_address), p_pickup_date, p_cargo,
    p_truck_type, trim(p_description), p_weight, p_volume, trim(p_recipient_name), v_phone, v_km, v_price, v_price, v_offers, not v_offers, case when not v_offers then now() end, lpad((floor(random() * 1000000))::int::text, 6, '0')) returning id into v_id;
  perform public.fret_event(v_id, 'disponible', v_uid, case when v_offers then 'Demande publiée : en attente d''offres de transporteurs' else 'Demande publiée et payée : en attente d''un chauffeur' end);
  return v_id;
end;
$$;
create or replace function public.fret_my_otp(p_mission uuid) returns text
language sql stable security definer set search_path = public as $$
  select otp from public.fret_missions where id = p_mission and auth.uid() in (shipper_id, payer_id) and status in ('disponible', 'acceptee', 'en_cours')
$$;
create or replace function public.fret_cancel(p_mission uuid) returns int
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v_refund int;
begin
  select * into m from public.fret_missions where id = p_mission for update;
  if not found or auth.uid() is null or auth.uid() not in (m.shipper_id, m.payer_id) then raise exception 'Mission introuvable'; end if;
  if m.status not in ('disponible', 'acceptee') then raise exception 'La marchandise est déjà en route : annulation impossible'; end if;
  if public.fret_open_claim(p_mission) then raise exception 'Un litige est ouvert : attendez la décision de l''équipe'; end if;
  v_refund := public.fret_refund_now(m);
  perform public.fret_settle(p_mission, v_refund, 'annulee', 'Annulé par le client', 'client');
  return v_refund;
end;
$$;
create or replace function public.fret_stars(p_uid uuid, p_carrier boolean) returns table (stars numeric, ratings int)
language sql stable security definer set search_path = public as $$ select round(avg(r.stars), 1), count(*)::int from public.fret_ratings r where r.target_id = p_uid and r.by_shipper = p_carrier $$;
create or replace function public.fret_offer_list(p_mission uuid)
returns table (id uuid, carrier text, fleet boolean, stars numeric, ratings int, delivered int, dropped int, truck text, price_fcfa int, note text, since date)
language sql stable security definer set search_path = public as $$
  select o.id, public.fret_carrier_name(o.carrier_id), public.fret_has_role(o.carrier_id, 'flotte_fret'), s.stars, s.ratings,
         (select count(*)::int from public.fret_missions x where x.carrier_id = o.carrier_id and x.status = 'livree'), (select count(*)::int from public.fret_drops d where d.carrier_id = o.carrier_id and d.created_at > now() - interval '6 months'),
         t.model || ', ' || replace(t.volume_m3::text, '.0', '') || ' m³, ' || t.payload_kg || ' kg', o.price_fcfa, o.note, p.created_at::date
  from public.fret_missions m join public.fret_offers o on o.mission_id = m.id and o.status = 'envoyee' join public.fret_trucks t on t.id = o.truck_id join public.profiles p on p.id = o.carrier_id
  cross join lateral public.fret_stars(o.carrier_id, true) s
  where m.id = p_mission and m.status = 'disponible' and auth.uid() in (m.shipper_id, m.payer_id) order by o.price_fcfa, s.stars desc nulls last
$$;

-- ========================= TRANSPORTEUR =========================
create or replace function public.fret_carrier_check() returns void
language plpgsql stable security definer set search_path = public as $$
declare v text;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  v := public.fret_role_error(auth.uid(), array['chauffeur_fret', 'flotte_fret'], 'Rôle Chauffeur Fret ou Entreprise de transport Fret non activé : demandez-le depuis Mon compte');
  if v is not null and v not like 'Document%' then raise exception '%', v; end if;
end;
$$;
create or replace function public.fret_add_truck(p_plate text, p_model text, p_type fret_truck_type, p_volume numeric, p_payload int) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  perform public.fret_carrier_check();
  if coalesce(trim(p_plate), '') = '' or coalesce(trim(p_model), '') = '' then raise exception 'Plaque et modèle obligatoires'; end if;
  if p_volume is null or p_volume <= 0 or p_volume > 200 then raise exception 'Volume de 0,1 à 200 m³'; end if;
  if p_payload is null or p_payload not between 500 and 60000 then raise exception 'Charge utile de 500 à 60 000 kg'; end if;
  insert into public.fret_trucks (owner_id, plate, model, truck_type, volume_m3, payload_kg)
  values (auth.uid(), upper(trim(p_plate)), trim(p_model), p_type, p_volume, p_payload) returning id into v_id;
  return v_id;
exception when unique_violation then raise exception 'Cette plaque est déjà enregistrée';
end;
$$;
create or replace function public.fret_truck_pause(p_truck uuid, p_paused boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_paused and exists (select 1 from public.fret_missions where truck_id = p_truck and status in ('acceptee', 'en_cours')) then raise exception 'Ce camion a des missions en cours ou à venir : changez leur camion d''abord'; end if;
  update public.fret_trucks set paused = coalesce(p_paused, false) where id = p_truck and owner_id = auth.uid();
  if not found then raise exception 'Camion introuvable'; end if;
end;
$$;

-- Attribution, commune à l'acceptation directe et au choix d'une offre.
create or replace function public.fret_take(p_mission uuid, p_carrier uuid, p_truck uuid, p_driver uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v text;
begin
  perform pg_advisory_xact_lock(hashtext('fret' || x)) from unnest(array[p_truck::text, p_driver::text]) x order by x;
  select * into m from public.fret_missions where id = p_mission for update;
  if not found or m.status <> 'disponible' then raise exception 'Mission déjà prise ou annulée'; end if;
  if p_carrier in (m.shipper_id, m.payer_id) or p_driver in (m.shipper_id, m.payer_id) then raise exception 'Vous ne pouvez pas transporter votre propre demande'; end if;
  v := public.fret_drive_error(p_carrier, p_driver, p_truck);
  if v is null and (select truck_type from public.fret_trucks where id = p_truck) <> m.truck_type then v := 'Type de camion incompatible avec cette mission'; end if;
  v := coalesce(v, public.fret_slot_error(p_truck, p_driver, m.origin, m.destination, m.pickup_date, m.km, m.volume_m3, m.weight_kg));
  if v is not null then raise exception '%', v; end if;
  update public.fret_missions set carrier_id = p_carrier, driver_id = p_driver, truck_id = p_truck, status = 'acceptee', accepted_at = now(), updated_at = now() where id = p_mission;
  perform public.fret_event(p_mission, 'acceptee', auth.uid(), 'Transporteur trouvé');
end;
$$;
drop function public.fret_accept(uuid, uuid);
create function public.fret_accept(p_mission uuid, p_truck uuid, p_driver uuid default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  perform public.fret_sweep();
  if exists (select 1 from public.fret_missions where id = p_mission and offers_mode) then raise exception 'Ce client compare des offres : proposez votre prix'; end if;
  perform public.fret_take(p_mission, auth.uid(), p_truck, coalesce(p_driver, auth.uid()));
end;
$$;
create or replace function public.fret_offer(p_mission uuid, p_truck uuid, p_driver uuid, p_price int, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v text; v_driver uuid := coalesce(p_driver, auth.uid()); v_note text := nullif(left(trim(coalesce(p_note, '')), 300), ''); v_min int; v_max int;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  perform public.fret_sweep();
  select * into m from public.fret_missions where id = p_mission for update;
  if not found or m.status <> 'disponible' or not m.offers_mode then raise exception 'Cette demande n''attend plus d''offre'; end if;
  if auth.uid() in (m.shipper_id, m.payer_id) or v_driver in (m.shipper_id, m.payer_id) then raise exception 'Vous ne pouvez pas transporter votre propre demande'; end if;
  v := public.fret_drive_error(auth.uid(), v_driver, p_truck);
  if v is null and (select truck_type from public.fret_trucks where id = p_truck) <> m.truck_type then v := 'Type de camion incompatible avec cette mission'; end if;
  v := coalesce(v, public.fret_slot_error(p_truck, v_driver, m.origin, m.destination, m.pickup_date, m.km, m.volume_m3, m.weight_kg));
  if v is not null then raise exception '%', v; end if;
  v_min := ceil(m.quote_fcfa * 0.7); v_max := floor(m.quote_fcfa * 1.3);
  if p_price is null or p_price not between v_min and v_max then raise exception 'Prix entre % et % FCFA pour cette demande', v_min, v_max; end if;
  if public.carpool_has_contact(v_note) then raise exception 'Pas de numéro, d''adresse ni de lien dans l''offre : le téléphone s''affiche une fois l''offre choisie'; end if;
  insert into public.fret_offers (mission_id, carrier_id, truck_id, driver_id, price_fcfa, note) values (p_mission, auth.uid(), p_truck, v_driver, p_price, v_note)
  on conflict (mission_id, carrier_id) do update set truck_id = excluded.truck_id, driver_id = excluded.driver_id, price_fcfa = excluded.price_fcfa, note = excluded.note, status = 'envoyee', updated_at = now();
  perform public.notif_send(m.shipper_id, 'offres:' || m.id, 'Offre reçue : ' || public.notif_fcfa(p_price), public.fret_carrier_name(auth.uid()) || ', ' || m.origin || ' → ' || m.destination || ' (' || m.ref || ')', '/fret');
end;
$$;
create or replace function public.fret_offer_withdraw(p_mission uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.fret_offers set status = 'retiree', updated_at = now() where mission_id = p_mission and carrier_id = auth.uid() and status = 'envoyee';
  if not found then raise exception 'Offre introuvable ou déjà traitée'; end if;
end;
$$;
create or replace function public.fret_choose(p_offer uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.fret_offers; m public.fret_missions; v text; v_payer uuid; r record;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  perform public.fret_sweep();
  select * into o from public.fret_offers where id = p_offer;
  select * into m from public.fret_missions where id = o.mission_id for update;
  if m.id is null or auth.uid() not in (m.shipper_id, m.payer_id) then raise exception 'Offre introuvable'; end if;
  select * into o from public.fret_offers where id = p_offer for update;
  if m.status <> 'disponible' or o.status <> 'envoyee' then raise exception 'Cette offre n''est plus valable'; end if;
  if not exists (select 1 from public.profiles where id = m.shipper_id and status = 'actif') then raise exception 'Compte bloqué'; end if;
  v := coalesce(public.fret_drive_error(o.carrier_id, o.driver_id, o.truck_id), public.fret_slot_error(o.truck_id, o.driver_id, m.origin, m.destination, m.pickup_date, m.km, m.volume_m3, m.weight_kg));
  if v is not null then raise exception 'Ce transporteur n''est plus disponible : choisissez une autre offre'; end if;
  v_payer := public.fret_charge(m.company_id, m.shipper_id, o.price_fcfa, 'Fret ' || m.origin || ' → ' || m.destination || ' (' || m.ref || ')');
  update public.fret_missions set price_fcfa = o.price_fcfa, paid = true, paid_at = now(), payer_id = v_payer where id = m.id;
  perform public.fret_take(m.id, o.carrier_id, o.truck_id, o.driver_id);
  update public.fret_offers set status = 'choisie', updated_at = now() where id = p_offer;
  for r in update public.fret_offers set status = 'refusee', updated_at = now() where mission_id = m.id and status = 'envoyee' returning carrier_id loop
    perform public.notif_send(r.carrier_id, 'offre-fret:' || m.id, 'Offre non retenue', m.origin || ' → ' || m.destination || ' (' || m.ref || ')', public.fret_home(r.carrier_id));
  end loop;
end;
$$;

-- Demandes que mes camions peuvent prendre. back : « retour » (trajet inverse d'une mission) ou « proche » (part de la ville où un camion arrive).
drop function public.fret_open_missions();
create function public.fret_open_missions()
returns table (id uuid, origin text, destination text, pickup_address text, delivery_address text, pickup_date date, cargo_type fret_cargo_type, truck_type fret_truck_type, description text,
               weight_kg int, volume_m3 numeric, km int, price_fcfa int, net_fcfa int, offers_mode boolean, back text, trucks jsonb, my_price int, client_stars numeric, client_ratings int)
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  perform public.fret_sweep();
  if public.fret_role_error(auth.uid(), array['chauffeur_fret', 'flotte_fret'], 'non') is not null then return; end if;
  return query
  with mine as materialized (select t.* from public.fret_trucks t where t.owner_id = auth.uid() and public.fret_truck_error(auth.uid(), t.id) is null),
  open as (select m.* from public.fret_missions m where m.status = 'disponible' and auth.uid() not in (m.shipper_id, m.payer_id) and m.truck_type in (select t.truck_type from mine t) order by m.pickup_date, m.created_at limit 200)
  select m.id, m.origin, m.destination, m.pickup_address, m.delivery_address, m.pickup_date, m.cargo_type, m.truck_type, m.description, m.weight_kg, m.volume_m3, m.km, m.price_fcfa,
         m.price_fcfa - round(m.price_fcfa * 0.08)::int, m.offers_mode, u.back, u.trucks, (select o.price_fcfa from public.fret_offers o where o.mission_id = m.id and o.carrier_id = auth.uid() and o.status = 'envoyee'), s.stars, s.ratings
  from open m
  cross join lateral (
    select jsonb_agg(jsonb_build_object('id', t.id, 'plate', t.plate) order by b.b nulls last, t.plate) trucks, min(b.b) back from mine t
    cross join lateral (select max(case when x.origin = m.destination then 'retour' else 'proche' end) b from public.fret_missions x      -- « retour » passe avant « proche »
      where x.truck_id = t.id and x.destination = m.origin and (x.status in ('acceptee', 'en_cours') or (x.status = 'livree' and x.ended_at > now() - interval '3 days'))
        and m.pickup_date between x.pickup_date + public.fret_days(x.km) and x.pickup_date + public.fret_days(x.km) + 3) b
    where t.truck_type = m.truck_type and public.fret_slot_error(t.id, null, m.origin, m.destination, m.pickup_date, m.km, m.volume_m3, m.weight_kg) is null) u
  cross join lateral public.fret_stars(m.shipper_id, false) s
  where u.trucks is not null
  order by case u.back when 'retour' then 0 when 'proche' then 1 else 2 end, m.pickup_date, m.created_at limit 40;
end;
$$;

drop function public.fret_driver_cancel(uuid);
-- Le transporteur se désiste : la demande repart. Mode offres : le client est remboursé et peut choisir une autre offre.
create function public.fret_driver_cancel(p_mission uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; r record;
begin
  select * into m from public.fret_missions where id = p_mission and carrier_id = auth.uid() for update;
  if not found or m.status <> 'acceptee' then raise exception 'Mission introuvable ou déjà en route'; end if;
  if public.fret_open_claim(p_mission) then raise exception 'Un litige est ouvert : attendez la décision de l''équipe'; end if;
  insert into public.fret_drops (mission_id, carrier_id, driver_id) values (p_mission, m.carrier_id, m.driver_id);
  if m.offers_mode then
    perform public.wallet_post(m.payer_id, m.price_fcfa, 'remboursement', 'Remboursement fret ' || m.ref, auth.uid());
    for r in update public.fret_offers set status = case when carrier_id = m.carrier_id then 'retiree' else 'envoyee' end, updated_at = now() where mission_id = p_mission and status in ('choisie', 'refusee') returning carrier_id, status loop
      if r.status = 'envoyee' then perform public.notif_send(r.carrier_id, 'offre-fret:' || m.id, 'Votre offre est de nouveau à l''étude', m.origin || ' → ' || m.destination || ' (' || m.ref || ')', public.fret_home(r.carrier_id)); end if;
    end loop;
  end if;
  update public.fret_missions set carrier_id = null, driver_id = null, truck_id = null, status = 'disponible', accepted_at = null, paid = not m.offers_mode, paid_at = case when m.offers_mode then null else m.paid_at end,
         price_fcfa = case when m.offers_mode then m.quote_fcfa else m.price_fcfa end, updated_at = now() where id = p_mission;
  perform public.fret_event(p_mission, 'disponible', auth.uid(), 'Le transporteur s''est désisté : la demande est de nouveau disponible');
end;
$$;
-- Changer le camion ou le chauffeur avant l'enlèvement.
create or replace function public.fret_assign(p_mission uuid, p_truck uuid, p_driver uuid) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v text;
begin
  perform pg_advisory_xact_lock(hashtext('fret' || x)) from unnest(array[p_truck::text, p_driver::text]) x order by x;
  select * into m from public.fret_missions where id = p_mission and carrier_id = auth.uid() for update;
  if not found or m.status <> 'acceptee' then raise exception 'Mission introuvable ou déjà en route'; end if;
  if p_truck is null or p_driver is null then raise exception 'Choisissez un camion et un chauffeur'; end if;
  if p_driver in (m.shipper_id, m.payer_id) then raise exception 'Le client ne peut pas être le chauffeur'; end if;
  v := public.fret_drive_error(auth.uid(), p_driver, p_truck);
  if v is null and (select truck_type from public.fret_trucks where id = p_truck) <> m.truck_type then v := 'Type de camion incompatible avec cette mission'; end if;
  v := coalesce(v, public.fret_slot_error(p_truck, p_driver, m.origin, m.destination, m.pickup_date, m.km, m.volume_m3, m.weight_kg, m.id));
  if v is not null then raise exception '%', v; end if;
  update public.fret_missions set truck_id = p_truck, driver_id = p_driver, updated_at = now() where id = p_mission;
  if p_driver <> m.driver_id then
    perform public.notif_send(p_driver, 'fret:' || m.id, 'Mission de fret à conduire', m.origin || ' → ' || m.destination || ', enlèvement le ' || to_char(m.pickup_date, 'DD/MM'), '/fret/chauffeur');
    perform public.notif_send(m.driver_id, 'fret:' || m.id, 'Mission confiée à un autre chauffeur', m.origin || ' → ' || m.destination || ' (' || m.ref || ')', '/fret/chauffeur');
  end if;
end;
$$;
create or replace function public.fret_start(p_mission uuid, p_measured_kg int) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; t public.fret_trucks; v_kg bigint;
begin
  select * into m from public.fret_missions where id = p_mission and auth.uid() in (driver_id, carrier_id) for update;
  if not found or m.status <> 'acceptee' then raise exception 'Mission introuvable ou pas à cette étape'; end if;
  if m.pickup_date > public.doc_today() + 1 then raise exception 'Trop tôt : l''enlèvement est prévu le %', to_char(m.pickup_date, 'DD/MM'); end if;
  select * into t from public.fret_trucks where id = m.truck_id for update;
  if p_measured_kg is null or p_measured_kg <= 0 then raise exception 'Poids constaté obligatoire'; end if;
  if exists (select 1 from public.fret_missions where truck_id = m.truck_id and status = 'en_cours' and (origin <> m.origin or destination <> m.destination)) then raise exception 'Ce camion est encore en route pour une autre livraison : terminez-la d''abord'; end if;
  select coalesce(sum(measured_weight_kg), 0) into v_kg from public.fret_missions where truck_id = m.truck_id and status = 'en_cours';
  if v_kg + p_measured_kg > t.payload_kg then raise exception 'Surcharge : il reste % kg de charge utile', t.payload_kg - v_kg; end if;
  if p_measured_kg > m.weight_kg * 1.15 then raise exception 'Poids constaté supérieur de plus de 15 %% au poids déclaré (% kg) : enlèvement refusé', m.weight_kg; end if;
  update public.fret_missions set status = 'en_cours', measured_weight_kg = p_measured_kg, updated_at = now() where id = p_mission;
  perform public.fret_event(p_mission, 'en_cours', auth.uid(), 'Marchandise enlevée et pesée (' || p_measured_kg || ' kg) : en route');
end;
$$;
-- Renvoie le net versé au transporteur ; 0 si l'argent est gardé (litige du client), null pour un chauffeur salarié.
create or replace function public.fret_deliver(p_mission uuid, p_otp text) returns int
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions;
begin
  select * into m from public.fret_missions where id = p_mission and auth.uid() in (driver_id, carrier_id) for update;
  if not found or m.status <> 'en_cours' then raise exception 'Mission introuvable ou pas en cours'; end if;
  if m.otp <> trim(coalesce(p_otp, '')) then raise exception 'Code de livraison incorrect : demandez-le au destinataire'; end if;
  if public.fret_open_claim(p_mission, true) then
    update public.fret_missions set status = 'livree', held = true, ended_at = now(), updated_at = now() where id = p_mission;
    perform public.fret_event(p_mission, 'livree', auth.uid(), 'Livré au destinataire contre son code');
  else perform public.fret_settle(p_mission, 0, 'livree', 'Livré au destinataire contre son code');
  end if;
  return (select case when carrier_id = auth.uid() then driver_net_fcfa end from public.fret_missions where id = p_mission);
end;
$$;

-- ========================= FLOTTE =========================
create or replace function public.fret_fleet_check() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.fret_has_role(auth.uid(), 'flotte_fret') or not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Rôle Entreprise de transport Fret non activé : demandez-le depuis Mon compte'; end if;
end;
$$;
create or replace function public.fret_fleet_save(p_name text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.fret_fleet_check();
  if length(trim(coalesce(p_name, ''))) not between 2 and 60 then raise exception 'Nom de l''entreprise : 2 à 60 caractères'; end if;
  insert into public.fret_fleets (owner_id, name) values (auth.uid(), trim(p_name)) on conflict (owner_id) do update set name = excluded.name;
end;
$$;
create or replace function public.fret_fleet_name() returns text
language sql stable security definer set search_path = public as $$ select name from public.fret_fleets where owner_id = auth.uid() $$;
create or replace function public.fret_driver_invite(p_email text) returns void
language plpgsql security definer set search_path = public as $$
declare v_who uuid; v_name text;
begin
  perform public.fret_fleet_check();
  select name into v_name from public.fret_fleets where owner_id = auth.uid();
  if v_name is null then raise exception 'Donnez d''abord un nom à votre entreprise'; end if;
  select id into v_who from auth.users where lower(email) = lower(trim(p_email));
  if v_who = auth.uid() then raise exception 'Pour conduire vous-même, demandez le rôle Chauffeur Fret salarié depuis Mon compte'; end if;
  if v_who is null or not (public.fret_has_role(v_who, 'chauffeur_fret_salarie') or public.fret_has_role(v_who, 'chauffeur_fret')) then
    raise exception 'Aucun chauffeur Fret validé avec cet e-mail : la personne doit s''inscrire et obtenir le rôle Chauffeur Fret salarié';
  end if;
  insert into public.fret_drivers (fleet_id, driver_id) values (auth.uid(), v_who)
  on conflict (fleet_id, driver_id) do update set status = 'proposee', updated_at = now() where fret_drivers.status in ('refusee', 'terminee');
  if not found then raise exception 'Ce chauffeur est déjà dans votre flotte ou invité'; end if;
  perform public.notif_send(v_who, 'flotte-fret:' || auth.uid(), v_name || ' vous propose de conduire ses camions', 'Répondez depuis votre espace chauffeur', '/fret/chauffeur');
end;
$$;
create or replace function public.fret_driver_answer(p_fleet uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.fret_drivers set status = case when p_accept then 'active' else 'refusee' end, updated_at = now() where fleet_id = p_fleet and driver_id = auth.uid() and status = 'proposee';
  if not found then raise exception 'Proposition introuvable ou déjà traitée'; end if;
  perform public.notif_send(p_fleet, 'chauffeur-fret:' || auth.uid(), case when p_accept then 'Chauffeur ajouté à votre flotte' else 'Proposition refusée' end, (select full_name from public.profiles where id = auth.uid()), '/fret/flotte');
end;
$$;
create or replace function public.fret_driver_end(p_fleet uuid, p_driver uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_fleet boolean := auth.uid() = p_fleet;
begin
  if auth.uid() is null or auth.uid() not in (p_fleet, p_driver) then raise exception 'Chauffeur introuvable'; end if;
  if exists (select 1 from public.fret_missions where carrier_id = p_fleet and driver_id = p_driver and status in ('acceptee', 'en_cours')) then raise exception 'Ce chauffeur a des missions en cours ou à venir : confiez-les d''abord à un autre'; end if;
  update public.fret_drivers set status = 'terminee', updated_at = now() where fleet_id = p_fleet and driver_id = p_driver and status in ('proposee', 'active');
  if not found then raise exception 'Chauffeur introuvable'; end if;
  perform public.notif_send(case when v_fleet then p_driver else p_fleet end, 'flotte-fret:' || p_fleet, 'Fin de collaboration', case when v_fleet then public.fret_carrier_name(p_fleet) else (select full_name from public.profiles where id = p_driver) end, case when v_fleet then '/fret/chauffeur' else '/fret/flotte' end);
end;
$$;
create or replace function public.fret_my_fleets() returns table (fleet_id uuid, name text, status text)
language sql stable security definer set search_path = public as $$ select d.fleet_id, public.fret_carrier_name(d.fleet_id), d.status from public.fret_drivers d where d.driver_id = auth.uid() and d.status in ('proposee', 'active') order by 2 $$;

-- Mes camions : état, chargements prévus avec la place restante, chiffres de la période.
create or replace function public.fret_my_trucks(p_from date, p_to date)
returns table (id uuid, plate text, model text, truck_type fret_truck_type, volume_m3 numeric, payload_kg int, approved boolean, paused boolean, problem text, loads jsonb, missions int, km int, gross_fcfa bigint, commission_fcfa bigint, net_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select t.id, t.plate, t.model, t.truck_type, t.volume_m3, t.payload_kg, t.approved, t.paused, public.fret_truck_error(auth.uid(), t.id),
    (select jsonb_agg(l order by l->>'date') from (select jsonb_build_object('origin', m.origin, 'destination', m.destination, 'date', m.pickup_date, 'free_on', m.pickup_date + public.fret_days(min(m.km)), 'started', bool_or(m.status = 'en_cours'), 'missions', count(*),
        'left_m3', t.volume_m3 - sum(m.volume_m3), 'left_kg', t.payload_kg - sum(m.weight_kg)) l from public.fret_missions m where m.truck_id = t.id and m.status in ('acceptee', 'en_cours') group by m.origin, m.destination, m.pickup_date) x),
    s.n, s.km, s.g, s.c, s.net
  from public.fret_trucks t cross join lateral (select count(*) filter (where m.status = 'livree')::int n, coalesce(sum(m.km) filter (where m.status = 'livree'), 0)::int km, coalesce(sum(m.driver_net_fcfa + m.commission_fcfa), 0) g, coalesce(sum(m.commission_fcfa), 0) c, coalesce(sum(m.driver_net_fcfa), 0) net
    from public.fret_missions m where m.truck_id = t.id and m.carrier_id = auth.uid() and (m.ended_at at time zone 'Africa/Abidjan')::date between p_from and p_to) s
  where t.owner_id = auth.uid() order by t.created_at
$$;
create or replace function public.fret_fleet_people(p_from date, p_to date)
returns table (driver_id uuid, full_name text, phone text, status text, me boolean, problem text, upcoming int, delivered int, km int, stars numeric, ratings int, dropped int)
language sql stable security definer set search_path = public as $$
  select d.id, p.full_name, case when d.status = 'active' then p.phone end, d.status, d.id = auth.uid(), case when d.status = 'active' then public.fret_role_error(d.id, array['chauffeur_fret', 'chauffeur_fret_salarie'], 'Rôle de chauffeur plus actif') end,
    (select count(*)::int from public.fret_missions m where m.carrier_id = auth.uid() and m.driver_id = d.id and m.status in ('acceptee', 'en_cours')), s.n, s.km,
    (select round(avg(r.stars), 1) from public.fret_ratings r where r.target_id = auth.uid() and r.by_shipper and r.driver_id = d.id), (select count(*)::int from public.fret_ratings r where r.target_id = auth.uid() and r.by_shipper and r.driver_id = d.id),
    (select count(*)::int from public.fret_drops x where x.carrier_id = auth.uid() and x.driver_id = d.id and x.missed and (x.created_at at time zone 'Africa/Abidjan')::date between p_from and p_to)
  from (select x.driver_id as id, x.status from public.fret_drivers x where x.fleet_id = auth.uid() and x.status in ('proposee', 'active')
        union all select auth.uid(), 'active' where public.fret_has_role(auth.uid(), 'chauffeur_fret') or public.fret_has_role(auth.uid(), 'chauffeur_fret_salarie')) d
  join public.profiles p on p.id = d.id
  cross join lateral (select count(*)::int n, coalesce(sum(m.km), 0)::int km from public.fret_missions m where m.carrier_id = auth.uid() and m.driver_id = d.id and m.status = 'livree' and (m.ended_at at time zone 'Africa/Abidjan')::date between p_from and p_to) s
  order by d.id = auth.uid() desc, p.full_name
$$;

-- ========================= LISTES =========================
create or replace function public.fret_shipments()
returns table (id uuid, ref text, status fret_status, offers_mode boolean, paid boolean, origin text, destination text, pickup_date date, truck_type fret_truck_type, description text, weight_kg int, volume_m3 numeric, price_fcfa int, refunded_fcfa int,
  recipient_name text, recipient_phone text, otp text, company text, by_name text, carrier text, driver text, driver_phone text, truck text, offers int, refund_now int, late boolean, claim_open boolean, can_claim boolean, held boolean, rated int, end_reason text, ended_at timestamptz)
language sql stable security definer set search_path = public as $$
  select m.id, m.ref, m.status, m.offers_mode, m.paid, m.origin, m.destination, m.pickup_date, m.truck_type, m.description, m.weight_kg, m.volume_m3, m.price_fcfa, m.refunded_fcfa, m.recipient_name, m.recipient_phone,
    case when m.status in ('acceptee', 'en_cours') or (m.status = 'disponible' and m.paid) then m.otp end, c.name, case when m.shipper_id <> auth.uid() then s.full_name end,
    case when m.carrier_id is not null then public.fret_carrier_name(m.carrier_id) end, split_part(d.full_name, ' ', 1), case when m.status in ('acceptee', 'en_cours') then d.phone end, t.model || ' ' || t.plate,
    (select count(*)::int from public.fret_offers o where o.mission_id = m.id and o.status = 'envoyee'), public.fret_refund_now(m), m.status = 'acceptee' and m.pickup_date < public.doc_today(),
    public.fret_open_claim(m.id, true), m.carrier_id is not null and ((m.status = 'acceptee' and m.pickup_date <= public.doc_today()) or m.status = 'en_cours' or (m.status = 'livree' and m.ended_at > now() - interval '7 days')),
    m.held, (select r.stars from public.fret_ratings r where r.mission_id = m.id and r.by_shipper), m.end_reason, m.ended_at
  from public.fret_missions m join public.profiles s on s.id = m.shipper_id left join public.profiles d on d.id = m.driver_id left join public.fret_trucks t on t.id = m.truck_id left join public.fret_companies c on c.id = m.company_id
  where auth.uid() in (m.shipper_id, m.payer_id) order by (m.status in ('livree', 'annulee')), case when m.status in ('livree', 'annulee') then m.ended_at end desc, m.pickup_date limit 60
$$;
-- Missions que je conduis ou que mon entreprise transporte. Le chauffeur salarié ne voit pas les montants.
create or replace function public.fret_jobs()
returns table (id uuid, ref text, status fret_status, origin text, destination text, pickup_address text, delivery_address text, pickup_date date, truck_type fret_truck_type, description text, weight_kg int, measured_weight_kg int, volume_m3 numeric, net_fcfa int,
  client text, client_phone text, recipient_name text, recipient_phone text, truck_id uuid, plate text, driver_id uuid, driver text, i_drive boolean, i_carry boolean, fleet text, claim_open boolean, can_claim boolean, held boolean, rated int, end_reason text, ended_at timestamptz)
language sql stable security definer set search_path = public as $$
  select m.id, m.ref, m.status, m.origin, m.destination, m.pickup_address, m.delivery_address, m.pickup_date, m.truck_type, m.description, m.weight_kg, m.measured_weight_kg, m.volume_m3,
    case when m.carrier_id = auth.uid() then case when m.status in ('acceptee', 'en_cours') or m.held then m.price_fcfa - round(m.price_fcfa * 0.08)::int else m.driver_net_fcfa end end,
    coalesce(c.name, split_part(s.full_name, ' ', 1)), case when m.status in ('acceptee', 'en_cours') then s.phone end, m.recipient_name, case when m.status in ('acceptee', 'en_cours') then m.recipient_phone end,
    m.truck_id, t.plate, m.driver_id, d.full_name, m.driver_id = auth.uid(), m.carrier_id = auth.uid(), case when m.carrier_id <> auth.uid() then public.fret_carrier_name(m.carrier_id) end,
    public.fret_open_claim(m.id, false), (m.status = 'acceptee' and m.pickup_date <= public.doc_today()) or m.status = 'en_cours' or (m.status = 'livree' and m.ended_at > now() - interval '7 days'),
    m.held, (select r.stars from public.fret_ratings r where r.mission_id = m.id and not r.by_shipper), m.end_reason, m.ended_at
  from public.fret_missions m join public.profiles s on s.id = m.shipper_id join public.profiles d on d.id = m.driver_id join public.fret_trucks t on t.id = m.truck_id left join public.fret_companies c on c.id = m.company_id
  where auth.uid() in (m.driver_id, m.carrier_id) and (m.status in ('acceptee', 'en_cours') or m.held or m.ended_at > now() - interval '30 days')
  order by (m.status in ('livree', 'annulee')), case when m.status in ('livree', 'annulee') then m.ended_at end desc, m.pickup_date limit 80
$$;
create or replace function public.fret_carrier_rows(p_from date, p_to date, p_offset int default 0)
returns table (ended_at timestamptz, ref text, plate text, driver text, trip text, km int, status text, gross_fcfa int, commission_fcfa int, net_fcfa int)
language sql stable security definer set search_path = public as $$
  select m.ended_at, m.ref, t.plate, d.full_name, m.origin || ' → ' || m.destination, m.km, case when m.held then 'en litige' else m.status::text end, m.driver_net_fcfa + m.commission_fcfa, m.commission_fcfa, m.driver_net_fcfa
  from public.fret_missions m join public.fret_trucks t on t.id = m.truck_id join public.profiles d on d.id = m.driver_id
  where m.carrier_id = auth.uid() and m.status in ('livree', 'annulee') and (m.ended_at at time zone 'Africa/Abidjan')::date between p_from and p_to order by m.ended_at, m.id offset greatest(p_offset, 0) limit 1000
$$;
create or replace function public.fret_company_rows(p_from date, p_to date, p_offset int default 0)
returns table (paid_at timestamptz, ref text, who text, trip text, weight_kg int, status text, price_fcfa int, refunded_fcfa int, cost_fcfa int)
language sql stable security definer set search_path = public as $$
  select m.paid_at, m.ref, s.full_name, m.origin || ' → ' || m.destination, m.weight_kg, m.status::text, m.price_fcfa, m.refunded_fcfa, m.price_fcfa - m.refunded_fcfa
  from public.fret_missions m join public.fret_companies c on c.id = m.company_id and c.owner_id = auth.uid() join public.profiles s on s.id = m.shipper_id
  where m.paid and (m.paid_at at time zone 'Africa/Abidjan')::date between p_from and p_to order by m.paid_at, m.id offset greatest(p_offset, 0) limit 1000
$$;

-- ========================= NOTES =========================
create or replace function public.fret_rate(p_mission uuid, p_stars int, p_comment text default null) returns void
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v_client boolean;
begin
  select * into m from public.fret_missions where id = p_mission;
  if m.id is null or auth.uid() is null or (auth.uid() not in (m.shipper_id, m.payer_id) and (m.carrier_id is null or auth.uid() not in (m.carrier_id, m.driver_id))) then raise exception 'Mission introuvable'; end if;
  if m.status <> 'livree' then raise exception 'Vous pourrez noter une fois la marchandise livrée'; end if;
  if p_stars is null or p_stars not between 1 and 5 then raise exception 'Note de 1 à 5'; end if;
  v_client := auth.uid() in (m.shipper_id, m.payer_id);
  insert into public.fret_ratings (mission_id, by_shipper, rater_id, target_id, driver_id, stars, comment)
  values (p_mission, v_client, auth.uid(), case when v_client then m.carrier_id else m.shipper_id end, m.driver_id, p_stars, nullif(left(trim(coalesce(p_comment, '')), 300), ''));
exception when unique_violation then raise exception 'Cette mission est déjà notée';
end;
$$;
create or replace function public.fret_my_stars() returns table (stars numeric, ratings int, comments jsonb)
language sql stable security definer set search_path = public as $$
  select s.stars, s.ratings, (select jsonb_agg(jsonb_build_object('stars', r.stars, 'comment', r.comment) order by r.created_at desc) from (select * from public.fret_ratings x where x.target_id = auth.uid() and x.by_shipper and x.comment is not null order by x.created_at desc limit 5) r)
  from public.fret_stars(auth.uid(), true) s
$$;

-- ========================= PHOTOS =========================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('fret', 'fret', false, 5242880, array['image/jpeg', 'image/png', 'image/webp']);
create or replace function public.fret_involved(p_mission uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (select 1 from public.fret_missions m where m.id = p_mission and (auth.uid() in (m.shipper_id, m.payer_id) or auth.uid() = m.carrier_id or auth.uid() = m.driver_id or public.is_staff()))
$$;
create or replace function public.fret_can_photo(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin
  if p_name !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp)$' then return false; end if;
  return public.fret_involved(split_part(p_name, '/', 1)::uuid) and exists (select 1 from public.profiles where id = auth.uid() and status = 'actif')
    and (select count(*) from storage.objects o where o.bucket_id = 'fret' and split_part(o.name, '/', 1) = split_part(p_name, '/', 1)) < 12;
end;
$$;
create or replace function public.fret_can_see_photo(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
begin return p_name ~ '^[0-9a-f-]{36}/' and public.fret_involved(split_part(p_name, '/', 1)::uuid); end;
$$;
create policy fret_photo_upload on storage.objects for insert to authenticated with check (bucket_id = 'fret' and (select public.fret_can_photo(name)));
create policy fret_photo_read on storage.objects for select to authenticated using (bucket_id = 'fret' and (select public.fret_can_see_photo(name)));
create or replace function public.fret_photo_add(p_mission uuid, p_path text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.fret_involved(p_mission) then raise exception 'Mission introuvable'; end if;
  if split_part(coalesce(p_path, ''), '/', 1) <> p_mission::text or not exists (select 1 from storage.objects where bucket_id = 'fret' and name = p_path) then raise exception 'Photo introuvable : recommencez l''envoi'; end if;
  insert into public.fret_photos (mission_id, path, by_id, step) select p_mission, p_path, auth.uid(), status from public.fret_missions where id = p_mission;
exception when unique_violation then raise exception 'Photo déjà enregistrée';
end;
$$;
create or replace function public.fret_photo_list(p_mission uuid) returns table (id uuid, path text, place text, created_at timestamptz)
language sql stable security definer set search_path = public as $$ select f.id, f.path, f.step::text, f.created_at from public.fret_photos f where f.mission_id = p_mission and public.fret_involved(p_mission) order by f.created_at $$;

-- ========================= LITIGES =========================
create or replace function public.fret_claim(p_mission uuid, p_kind text, p_description text) returns text
language plpgsql security definer set search_path = public as $$
declare m public.fret_missions; v_client boolean; v_ref text; v_id uuid; r record;
begin
  select * into m from public.fret_missions where id = p_mission for update;
  if m.id is null or auth.uid() is null or m.carrier_id is null or auth.uid() not in (m.shipper_id, m.payer_id, m.carrier_id, m.driver_id) then raise exception 'Mission introuvable'; end if;
  if p_kind is null or p_kind not in ('absent', 'retard', 'dommage', 'perte', 'refus', 'poids', 'comportement', 'autre') then raise exception 'Choisissez un motif'; end if;
  if length(trim(coalesce(p_description, ''))) not between 10 and 1000 then raise exception 'Décrivez le problème en 10 à 1 000 caractères'; end if;
  if m.status = 'acceptee' and m.pickup_date > public.doc_today() then raise exception 'Le litige s''ouvre le jour de l''enlèvement. Avant, vous pouvez annuler'; end if;
  if m.status = 'annulee' then raise exception 'Cette mission est annulée'; end if;
  if m.status = 'livree' and m.ended_at < now() - interval '7 days' then raise exception 'Litige possible pendant 7 jours après la livraison'; end if;
  v_client := auth.uid() in (m.shipper_id, m.payer_id);
  v_ref := 'LIF-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  insert into public.fret_claims (ref, mission_id, by_shipper, claimant_id, kind, description) values (v_ref, p_mission, v_client, auth.uid(), p_kind, trim(p_description)) returning id into v_id;
  perform public.notif_team('litige-fret:' || v_id, 'Litige Fret à traiter', m.origin || ' → ' || m.destination || ' (' || m.ref || ')', '/admin/fret');
  perform public.notif_send(case when v_client then m.carrier_id else m.shipper_id end, 'litige-fret:' || v_id, 'Un litige est ouvert sur une mission', m.origin || ' → ' || m.destination || ' (' || m.ref || '). L''équipe Transvia l''examine', case when v_client then public.fret_home(m.carrier_id) else '/fret' end);
  return v_ref;
exception when unique_violation then raise exception 'Vous avez déjà un litige ouvert sur cette mission';
end;
$$;
create or replace function public.fret_my_claims() returns table (id uuid, ref text, mission_ref text, trip text, kind text, description text, status text, refund_fcfa int, decision_note text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select k.id, k.ref, m.ref, m.origin || ' → ' || m.destination, k.kind, k.description, k.status, k.refund_fcfa, k.decision_note, k.created_at
  from public.fret_claims k join public.fret_missions m on m.id = k.mission_id where k.claimant_id = auth.uid() order by k.created_at desc limit 20
$$;
create or replace function public.fret_claims_open()
returns table (id uuid, ref text, by_shipper boolean, kind text, description text, created_at timestamptz, mission_id uuid, mission_ref text, trip text, pickup_date date, mission_status fret_status, held boolean, price_fcfa int, refund_max int, weight_kg int, measured_weight_kg int,
  client text, client_phone text, carrier text, carrier_phone text, driver text, driver_phone text, carrier_claims int, other_open boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  return query
  select k.id, k.ref, k.by_shipper, k.kind, k.description, k.created_at, m.id, m.ref, m.origin || ' → ' || m.destination, m.pickup_date, m.status, m.held, m.price_fcfa, case when m.paid then m.price_fcfa - m.refunded_fcfa else 0 end, m.weight_kg, m.measured_weight_kg,
    s.full_name, s.phone, coalesce((select f.name from public.fret_fleets f where f.owner_id = m.carrier_id), c.full_name), c.phone, d.full_name, d.phone,
    (select count(*)::int from public.fret_claims x join public.fret_missions y on y.id = x.mission_id where y.carrier_id = m.carrier_id and x.by_shipper and x.status = 'accepte' and x.decided_at > now() - interval '6 months'),
    public.fret_open_claim(m.id, not k.by_shipper)
  from public.fret_claims k join public.fret_missions m on m.id = k.mission_id join public.profiles s on s.id = m.shipper_id left join public.profiles c on c.id = m.carrier_id left join public.profiles d on d.id = m.driver_id
  where k.status = 'ouvert' order by k.created_at limit 50;
end;
$$;
-- p_end : clore une mission encore en cours (code perdu, client ou transporteur absent). Sinon la mission continue, sans remboursement.
create or replace function public.fret_claim_decide(p_claim uuid, p_accept boolean, p_refund int, p_charge boolean, p_end boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare k public.fret_claims; m public.fret_missions; v_refund int := 0; v_charge int := 0; v_max int; v_who uuid; v_trip text;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_accept is null then raise exception 'Décision invalide'; end if;
  if coalesce(trim(p_note), '') = '' then raise exception 'Motif de la décision obligatoire'; end if;
  select * into k from public.fret_claims where id = p_claim;
  select * into m from public.fret_missions where id = k.mission_id for update;
  select * into k from public.fret_claims where id = p_claim for update;
  if k.id is null or k.status <> 'ouvert' then raise exception 'Litige introuvable ou déjà traité'; end if;
  if auth.uid() in (m.shipper_id, m.payer_id) or auth.uid() is not distinct from m.carrier_id or auth.uid() is not distinct from m.driver_id then raise exception 'Vous êtes concerné par ce litige : un autre membre de l''équipe doit décider'; end if;
  v_trip := m.origin || ' → ' || m.destination || ' (' || m.ref || ')';
  v_max := case when m.paid then m.price_fcfa - m.refunded_fcfa else 0 end; v_refund := coalesce(p_refund, 0);
  if v_refund < 0 or v_refund > v_max then raise exception 'Remboursement de 0 à % FCFA', v_max; end if;
  if not p_accept and k.by_shipper and v_refund > 0 then raise exception 'Un remboursement suppose d''accepter le litige'; end if;
  update public.fret_claims set status = case when p_accept then 'accepte' else 'rejete' end, decision_note = left(trim(p_note), 500), decided_at = now() where id = p_claim;

  if m.status in ('acceptee', 'en_cours') and coalesce(p_end, false) then
    if public.fret_open_claim(m.id) then raise exception 'L''autre partie a aussi un litige ouvert : décidez-le d''abord, sans clore la mission'; end if;
    perform public.fret_settle(m.id, v_refund, case when m.status = 'en_cours' and v_refund < m.price_fcfa then 'livree' else 'annulee' end::fret_status, 'Mission close par l''équipe Transvia', 'litige');
  elsif m.held and not public.fret_open_claim(m.id, true) then
    perform public.fret_settle(m.id, v_refund, 'livree', '', 'litige');
  elsif v_refund > 0 and m.status = 'livree' and not m.held then                -- déjà payé : reprise au transporteur si demandée, le reste est à la charge de Transvia
    if p_charge then
      select greatest(least(v_refund, m.driver_net_fcfa, balance_fcfa), 0)::int into v_charge from public.wallets where profile_id = m.carrier_id for update;
      if v_charge > 0 then perform public.wallet_post(m.carrier_id, -v_charge, 'ajustement_equipe', 'Litige ' || k.ref || ' — fret ' || m.ref, auth.uid()); end if;
    end if;
    perform public.wallet_post(m.payer_id, v_refund, 'remboursement', 'Litige ' || k.ref || ' — fret ' || m.ref, auth.uid());
    update public.fret_missions set refunded_fcfa = refunded_fcfa + v_refund, driver_net_fcfa = driver_net_fcfa - v_charge, updated_at = now() where id = m.id;
  elsif v_refund > 0 then raise exception '%', case when m.held then 'Décidez d''abord le litige du client : l''argent y est gardé' else 'La mission continue : pour rembourser, cochez « Clore la mission »' end;
  end if;
  update public.fret_claims set refund_fcfa = v_refund, charged_fcfa = v_charge where id = p_claim;
  foreach v_who in array array[m.shipper_id, m.carrier_id] loop
    perform public.notif_send(v_who, 'litige-fret:' || k.id, 'Litige tranché' || case when v_refund > 0 then ' : ' || public.notif_fcfa(v_refund) || ' remboursés au client' else '' end, v_trip || '. ' || trim(p_note), case when v_who = m.shipper_id then '/fret' else public.fret_home(v_who) end);
  end loop;
  perform public.log_admin('litige fret ' || k.ref || case when p_accept then ' accepté' else ' rejeté' end || ', remboursé ' || v_refund, k.claimant_id, p_note);
end;
$$;

-- ========================= NOTIFICATIONS =========================
create or replace function public.fret_on_mission() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_new boolean := tg_op = 'INSERT'; v_topic text := 'fret:' || new.id; v_trip text := new.origin || ' → ' || new.destination; v_what text; r record;
begin
  begin
    v_what := v_trip || ', ' || public.notif_fcfa(new.price_fcfa) || ' (' || new.ref || ')';
    if new.status = 'disponible' then
      for r in select t.owner_id, bool_or(exists (select 1 from public.fret_missions x where x.truck_id = t.id and x.status in ('acceptee', 'en_cours') and x.destination = new.origin and x.origin = new.destination
                 and new.pickup_date between x.pickup_date + public.fret_days(x.km) and x.pickup_date + public.fret_days(x.km) + 3)) as back
               from public.fret_trucks t join public.profile_roles p on p.profile_id = t.owner_id and p.role in ('chauffeur_fret', 'flotte_fret') and p.status = 'actif'
               where t.approved and not t.paused and t.truck_type = new.truck_type and t.payload_kg >= new.weight_kg and t.volume_m3 >= new.volume_m3 and t.owner_id not in (new.shipper_id, new.payer_id) group by t.owner_id limit 200 loop
        if v_new or not new.offers_mode then
          perform public.notif_send(r.owner_id, 'offre-' || v_topic, case when r.back then 'Retour chargé possible' when new.offers_mode then 'Demande de prix pour un fret' else 'Nouvelle mission de fret' end, v_what || ', enlèvement le ' || to_char(new.pickup_date, 'DD/MM'), public.fret_home(r.owner_id));
        end if;
      end loop;
      if not v_new then perform public.notif_send(new.shipper_id, v_topic, 'Le transporteur s''est désisté', v_trip || ' (' || new.ref || '). ' || case when new.offers_mode then 'Vous êtes remboursé : choisissez une autre offre' else 'Nous cherchons un autre chauffeur' end, '/fret'); end if;
      return null;
    end if;
    if old.status = 'disponible' then delete from public.notifications where topic = 'offre-' || v_topic and read_at is null; end if;
    if new.status = 'acceptee' then
      perform public.notif_send(new.shipper_id, v_topic, 'Un transporteur a accepté votre fret', v_what, '/fret');
      perform public.notif_send(new.carrier_id, v_topic, 'Votre offre est choisie', v_what || ', enlèvement le ' || to_char(new.pickup_date, 'DD/MM'), public.fret_home(new.carrier_id));
      if new.driver_id <> new.carrier_id then perform public.notif_send(new.driver_id, v_topic, 'Mission de fret à conduire', v_trip || ', enlèvement le ' || to_char(new.pickup_date, 'DD/MM'), '/fret/chauffeur'); end if;
    elsif new.status = 'en_cours' then perform public.notif_send(new.shipper_id, v_topic, 'Marchandise en route', v_what, '/fret');
    elsif new.end_reason = 'litige' then null;                                                     -- la décision est déjà annoncée
    elsif new.status = 'livree' then
      perform public.notif_send(new.shipper_id, v_topic, 'Marchandise livrée', v_what, '/fret');
      if new.driver_id <> new.carrier_id then perform public.notif_send(new.carrier_id, v_topic, 'Mission livrée', v_what, '/fret/flotte'); end if;
    else
      if new.end_reason in ('expiree', 'manquee') then
        perform public.notif_send(new.shipper_id, v_topic, case when new.end_reason = 'manquee' then 'Marchandise jamais enlevée : vous êtes remboursé' when new.paid then 'Aucun chauffeur trouvé : vous êtes remboursé' else 'Demande expirée sans offre choisie' end, v_what, '/fret', true);
      end if;
      if new.carrier_id is not null then
        perform public.notif_send(new.carrier_id, v_topic, case when new.end_reason = 'manquee' then 'Mission perdue : enlèvement jamais fait' else 'Mission annulée par le client' end, v_what, public.fret_home(new.carrier_id), new.end_reason = 'manquee');
        if new.driver_id <> new.carrier_id then perform public.notif_send(new.driver_id, v_topic, 'Mission annulée', v_trip || ' (' || new.ref || ')', '/fret/chauffeur', new.end_reason = 'manquee'); end if;
      end if;
    end if;
  exception when others then raise warning 'notification non envoyée (fret_missions) : %', sqlerrm;
  end;
  return null;
end;
$$;
drop trigger notif_insert on public.fret_missions; drop trigger notif_update on public.fret_missions;
create trigger notif_insert after insert on public.fret_missions for each row execute function public.fret_on_mission();
create trigger notif_update after update on public.fret_missions for each row when (new.status is distinct from old.status) execute function public.fret_on_mission();
do $$
declare p record; v_def text;
begin
  for p in select * from (values
    -- les papiers du rôle sont contrôlés par fret_drive_error, selon que la personne est indépendante ou salariée
    ('public.doc_activity_guard()', 'v_owner := new.driver_id; v_vehicle := new.truck_id; v_role := ''chauffeur_fret'';', 'v_owner := new.driver_id; v_vehicle := new.truck_id;'),
    ('public.notif_on_vehicle()', 'else ''/fret/chauffeur'' end;', 'else public.fret_home(new.owner_id) end;')) x(f, a, b) loop
    v_def := pg_get_functiondef(p.f::regprocedure);
    if strpos(v_def, p.a) = 0 then raise exception '% a changé : adapter le lot 18', p.f; end if;
    execute replace(v_def, p.a, p.b);
  end loop;
end $$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'fret\_%' and p.proname <> 'fret_track' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('fret_price', 'fret_event', 'fret_settle', 'fret_has_role', 'fret_home', 'fret_carrier_name', 'fret_role_error', 'fret_truck_error', 'fret_drive_error', 'fret_days', 'fret_gap', 'fret_slot_error', 'fret_open_claim',
      'fret_refund_now', 'fret_company_spent', 'fret_charge', 'fret_stars', 'fret_carrier_check', 'fret_take', 'fret_fleet_check', 'fret_involved', 'fret_on_mission') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;
