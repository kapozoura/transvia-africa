-- Lot 19, deuxième partie — compte entreprise commun à tous les services, et espace Croissance.
-- Le compte entreprise du Fret (lot 18) devient commun : mêmes tables, mêmes collaborateurs, mêmes plafonds.
-- Hypothèses à valider : l'entreprise paie par le Wallet de son propriétaire ; un accord est valable 48 h ; tout remboursement revient à l'entreprise ;
-- les campagnes sont préparées par la Croissance et validées par le Fondateur ; une personne reçoit au plus un message de campagne tous les 3 jours.

-- ========================= ENTREPRISE : TABLES =========================
alter table public.fret_companies
  add column monthly_budget_fcfa bigint check (monthly_budget_fcfa between 0 and 10000000000),          -- null : pas de budget global
  add column approval_above_fcfa bigint check (approval_above_fcfa between 0 and 1000000000),           -- null : pas d'accord à demander
  add column services text[] not null default array['covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports'];
alter table public.fret_company_members add column role text not null default 'collaborateur' check (role in ('collaborateur', 'responsable'));
create table public.corp_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.fret_companies(id),
  profile_id uuid not null references public.profiles(id),
  service text not null,
  args jsonb,                                            -- null pour le Fret : l'accord porte sur un montant
  label text not null,
  amount_fcfa bigint not null check (amount_fcfa > 0),
  reason text not null default '',
  status text not null default 'attente' check (status in ('attente', 'accordee', 'refusee', 'utilisee', 'annulee')),
  note text,
  decided_by uuid references public.profiles(id),
  decided_at timestamptz,
  created_at timestamptz not null default now()
);
create index corp_requests_company_idx on public.corp_requests (company_id, status);
create index corp_requests_profile_idx on public.corp_requests (profile_id, status);
create table public.corp_orders (                        -- une ligne par opération payée par une entreprise (le Fret garde la sienne dans fret_missions)
  service text not null,
  op_id uuid not null,
  company_id uuid not null references public.fret_companies(id),
  profile_id uuid not null references public.profiles(id),
  label text not null,
  reason text not null default '',
  paid_fcfa bigint not null check (paid_fcfa > 0),       -- caution de location comprise
  returned_fcfa bigint not null default 0,
  created_at timestamptz not null default now(),
  primary key (service, op_id)
);
create index corp_orders_company_idx on public.corp_orders (company_id, created_at);
create index corp_orders_profile_idx on public.corp_orders (profile_id, created_at);
alter table public.corp_requests enable row level security; alter table public.corp_orders enable row level security;
revoke all on public.corp_requests, public.corp_orders from anon, authenticated;

-- ========================= ENTREPRISE : RÈGLES =========================
create or replace function public.corp_month(p_at timestamptz) returns date language sql immutable set search_path = public as $$ select date_trunc('month', p_at at time zone 'Africa/Abidjan')::date $$;
-- Dépensé ce mois-ci, remboursements déduits, tous services. p_profile null : toute l'entreprise.
create or replace function public.corp_spent(p_company uuid, p_profile uuid default null) returns bigint
language sql stable security definer set search_path = public as $$
  select (coalesce((select sum(price_fcfa - refunded_fcfa) from public.fret_missions where company_id = p_company and paid and (p_profile is null or shipper_id = p_profile) and public.corp_month(paid_at) = public.corp_month(now())), 0)
        + coalesce((select sum(paid_fcfa - returned_fcfa) from public.corp_orders where company_id = p_company and (p_profile is null or profile_id = p_profile) and public.corp_month(created_at) = public.corp_month(now())), 0))::bigint
$$;
create or replace function public.fret_company_spent(p_company uuid, p_profile uuid) returns bigint
language sql stable security definer set search_path = public as $$ select public.corp_spent(p_company, p_profile) $$;
-- 'proprietaire', 'responsable', 'collaborateur' ou null
create or replace function public.corp_role(p_company uuid, p_profile uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when c.owner_id = p_profile then 'proprietaire' else (select m.role from public.fret_company_members m where m.company_id = c.id and m.profile_id = p_profile and m.status = 'actif') end from public.fret_companies c where c.id = p_company
$$;
-- Vérifie qu'une dépense est permise ; renvoie vrai si elle demande un accord. Verrouille l'entreprise : deux achats simultanés ne dépassent pas le plafond.
create or replace function public.corp_check(p_company uuid, p_profile uuid, p_service text, p_amount bigint) returns boolean
language plpgsql security definer set search_path = public as $$
declare c public.fret_companies; m public.fret_company_members; v bigint;
begin
  select * into c from public.fret_companies where id = p_company for update;
  if c.id is null or public.corp_role(p_company, p_profile) is null then raise exception 'Vous ne faites pas partie de cette entreprise'; end if;
  if c.owner_id <> p_profile then
    select * into m from public.fret_company_members where company_id = p_company and profile_id = p_profile;
    if not exists (select 1 from public.profiles where id = c.owner_id and status = 'actif') then raise exception 'Le compte de l''entreprise est bloqué'; end if;
    if not p_service = any (c.services) then raise exception 'Votre entreprise ne prend pas en charge ce service'; end if;
    v := m.monthly_cap_fcfa - public.corp_spent(p_company, p_profile);
    if p_amount > v then raise exception 'Plafond mensuel dépassé : il vous reste % FCFA ce mois-ci', greatest(v, 0); end if;
    if c.monthly_budget_fcfa is not null and public.corp_spent(p_company) + p_amount > c.monthly_budget_fcfa then raise exception 'Le budget mensuel de l''entreprise est atteint : prévenez son responsable'; end if;
  end if;
  if coalesce((select balance_fcfa from public.wallets where profile_id = c.owner_id), 0) < p_amount then
    raise exception '%', case when c.owner_id = p_profile then 'Solde Wallet insuffisant : il faut ' || p_amount || ' FCFA' else 'Solde Wallet de l''entreprise insuffisant : prévenez son responsable' end;
  end if;
  return c.owner_id <> p_profile and p_amount > coalesce(c.approval_above_fcfa, p_amount);
end;
$$;
create or replace function public.corp_ask(p_company uuid, p_service text, p_args jsonb, p_label text, p_amount bigint, p_reason text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; r record;
begin
  if (select count(*) from public.corp_requests where profile_id = auth.uid() and status = 'attente') >= 20 then raise exception 'Vingt demandes en attente au maximum'; end if;
  insert into public.corp_requests (company_id, profile_id, service, args, label, amount_fcfa, reason) values (p_company, auth.uid(), p_service, p_args, p_label, p_amount, left(trim(coalesce(p_reason, '')), 200)) returning id into v_id;
  for r in select owner_id as id from public.fret_companies where id = p_company union select profile_id from public.fret_company_members where company_id = p_company and role = 'responsable' and status = 'actif' loop
    perform public.notif_send(r.id, 'accord:' || v_id, 'Accord demandé : ' || public.notif_fcfa(p_amount), (select full_name from public.profiles where id = auth.uid()) || ' · ' || p_label, '/entreprise');
  end loop;
  return v_id;
end;
$$;
-- Fret : même compte, mêmes règles. Au-dessus du seuil, il faut un accord obtenu avant (demandé depuis la page Entreprise), ou que le propriétaire paie lui-même.
create or replace function public.fret_charge(p_company uuid, p_shipper uuid, p_amount int, p_label text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_payer uuid := p_shipper; v_bal bigint; v_req uuid;
begin
  if p_company is not null then
    select owner_id into v_payer from public.fret_companies where id = p_company;
    if public.corp_check(p_company, p_shipper, 'fret', p_amount) and auth.uid() is distinct from v_payer then
      select id into v_req from public.corp_requests where company_id = p_company and profile_id = p_shipper and service = 'fret' and status = 'accordee' and decided_at > now() - interval '48 hours' and amount_fcfa >= p_amount order by amount_fcfa, decided_at limit 1 for update;
      if v_req is null then raise exception 'Au-dessus de % FCFA, il faut l''accord de votre entreprise : demandez-le depuis la page Entreprise, puis recommencez', (select approval_above_fcfa from public.fret_companies where id = p_company); end if;
      update public.corp_requests set status = 'utilisee' where id = v_req;
    end if;
  end if;
  select balance_fcfa into v_bal from public.wallets where profile_id = v_payer;
  if v_bal is null or v_bal < p_amount then raise exception 'Solde Wallet insuffisant : il faut % FCFA', p_amount; end if;
  perform public.wallet_post(v_payer, -p_amount, 'paiement', p_label, auth.uid());
  return v_payer;
end;
$$;

-- ========================= ENTREPRISE : ACHAT =========================
create or replace function public.corp_texts(p jsonb) returns text[] language sql immutable set search_path = public as $$ select coalesce(array_agg(x), '{}') from jsonb_array_elements_text(case when jsonb_typeof(p) = 'array' then p else '[]' end) x $$;
create or replace function public.corp_label(p_service text, p_route text) returns text language sql immutable set search_path = public as $$ select case p_service when 'vtc' then 'VTC' when 'transports' then 'Titre' else initcap(p_service) end || ' ' || p_route $$;
create or replace function public.corp_run(p_service text, a jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  case p_service
    when 'autocar' then perform public.bus_book((a->>'p_departure')::uuid, a->'p_seats', coalesce((a->>'p_baggage_extra')::int, 0));
    when 'vtc' then perform public.vtc_book(a->>'p_pickup', a->>'p_dropoff', (a->>'p_category')::vtc_category, public.corp_texts(a->'p_stops'), (a->>'p_at')::timestamptz, a->>'p_name', a->>'p_phone');
    when 'covoiturage' then perform public.carpool_book((a->>'p_trip')::uuid, (a->>'p_seats')::int, a->>'p_from', a->>'p_to', coalesce(a->>'p_luggage', 'petit'), public.corp_texts(a->'p_needs'), coalesce((a->>'p_series')::boolean, false));
    when 'colis' then perform public.colis_send((a->>'p_departure')::uuid, a->>'p_recipient_name', a->>'p_recipient_phone', (a->>'p_weight')::numeric, (a->>'p_size')::colis_size, (a->>'p_service')::colis_service, (a->>'p_tier')::colis_tier,
      (a->>'p_declared')::int, coalesce((a->>'p_forbidden_ack')::boolean, false), nullif(a->'p_pickup', 'null'), nullif(a->'p_delivery', 'null'));
    when 'transports' then perform public.tp_buy((a->>'p_kind')::tp_pass_kind, (a->>'p_target')::uuid, (a->>'p_start')::date, (a->>'p_expected')::int);
    when 'location' then perform public.rental_request((a->>'p_vehicle')::uuid, (a->>'p_start')::date, (a->>'p_end')::date, coalesce((a->>'p_with_driver')::boolean, false), a->>'p_license', coalesce((a->>'p_license_ok')::boolean, false), (a->>'p_expected')::int);
    else raise exception 'Service inconnu';
  end case;
end;
$$;
-- Ce que l'opération coûte vraiment au client aujourd'hui, caution de location comprise tant qu'elle est bloquée ou gardée.
create or replace function public.corp_cost(p_service text, p_op uuid) returns bigint
language sql stable security definer set search_path = public as $$
  select (o.paid - o.refunded + coalesce((select case when b.status in ('demandee', 'acceptee', 'en_cours', 'litige') then b.deposit_fcfa else b.deposit_kept_fcfa end from public.rental_bookings b where p_service = 'location' and b.id = p_op), 0))::bigint
  from public.fin_ops o where o.service = p_service and o.id = p_op
$$;
-- Exécute l'achat au nom de l'utilisateur connecté, avec l'argent de l'entreprise. p_max : montant accordé (null : achat direct).
-- L'achat est d'abord essayé puis annulé pour connaître son prix exact : les règles de chaque service restent à un seul endroit.
create or replace function public.corp_buy(p_company uuid, p_service text, p_args jsonb, p_reason text, p_max bigint default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_owner uuid; v_name text; v_from bigint; v_total bigint; v_real bigint; v_label text; v_ask boolean; n int;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if p_service = 'fret' then raise exception 'Service inconnu'; end if;
  select owner_id, name into v_owner, v_name from public.fret_companies where id = p_company for update;
  if public.corp_role(p_company, v_uid) is null then raise exception 'Vous ne faites pas partie de cette entreprise'; end if;
  begin
    perform public.wallet_post(v_uid, 1000000000, 'entreprise', 'Calcul du prix', v_uid);
    select max(id) into v_from from public.wallet_entries where profile_id = v_uid;
    perform public.corp_run(p_service, p_args);
    select -sum(amount_fcfa) into v_total from public.wallet_entries where profile_id = v_uid and id > v_from and kind = 'paiement';
    select public.corp_label(p_service, min(o.route)) || case when count(*) > 1 then ' (' || count(*) || ' trajets)' else '' end into v_label from public.fin_ops o where o.service = p_service and o.payer_id = v_uid and o.paid_at = now()
      and not exists (select 1 from public.corp_orders k where k.service = o.service and k.op_id = o.id);
    raise exception 'corp_essai' using errcode = 'TV001';
  exception when sqlstate 'TV001' then null;
  end;
  if coalesce(v_total, 0) <= 0 or v_label is null then raise exception 'Cet achat ne peut pas être payé par l''entreprise'; end if;
  v_ask := public.corp_check(p_company, v_uid, p_service, v_total);
  if p_max is not null then
    if v_total > p_max then raise exception 'Le prix est passé à % FCFA, au-dessus du montant accordé : faites une nouvelle demande', v_total; end if;
  elsif v_ask then
    return jsonb_build_object('status', 'attente', 'amount', v_total, 'label', v_label, 'request', public.corp_ask(p_company, p_service, p_args, v_label, v_total, p_reason));
  end if;
  if v_owner <> v_uid then
    perform public.wallet_post(v_owner, -v_total, 'entreprise', v_label || ' — ' || (select full_name from public.profiles where id = v_uid), v_uid);
    perform public.wallet_post(v_uid, v_total, 'entreprise', 'Pris en charge par ' || v_name, v_uid);
  end if;
  select coalesce(max(id), 0) into v_from from public.wallet_entries where profile_id = v_uid;
  perform public.corp_run(p_service, p_args);
  select -sum(amount_fcfa) into v_real from public.wallet_entries where profile_id = v_uid and id > v_from and kind = 'paiement';
  insert into public.corp_orders (service, op_id, company_id, profile_id, label, reason, paid_fcfa)
  select o.service, o.id, p_company, v_uid, public.corp_label(o.service, o.route), left(trim(coalesce(p_reason, '')), 200), public.corp_cost(o.service, o.id) from public.fin_ops o
  where o.service = p_service and o.payer_id = v_uid and o.paid_at = now() and not exists (select 1 from public.corp_orders k where k.service = o.service and k.op_id = o.id);
  get diagnostics n = row_count;
  if v_real is distinct from v_total or n = 0 or v_total <> (select sum(paid_fcfa) from public.corp_orders where service = p_service and profile_id = v_uid and created_at = now() and company_id = p_company) then raise exception 'Le prix vient de changer : recommencez'; end if;
  return jsonb_build_object('status', 'fait', 'amount', v_total, 'label', v_label);
end;
$$;
create or replace function public.corp_order(p_company uuid, p_service text, p_args jsonb, p_reason text default '') returns jsonb
language sql security definer set search_path = public as $$ select public.corp_buy(p_company, p_service, p_args, p_reason, null) $$;

-- Tout remboursement d'un achat payé par l'entreprise lui revient, à la fin de la transaction (les fonctions des services ne changent pas).
create or replace function public.corp_on_refund() returns trigger
language plpgsql security definer set search_path = public as $$
declare k public.corp_orders; v_op uuid := case when tg_table_name = 'colis_claims' then (to_jsonb(new)->>'parcel_id')::uuid else new.id end; v bigint; v_owner uuid; v_name text;
begin
  select * into k from public.corp_orders where service = tg_argv[0] and op_id = v_op for update;
  if not found then return null; end if;
  v := k.paid_fcfa - k.returned_fcfa - public.corp_cost(k.service, v_op);
  if v is null or v <= 0 then return null; end if;                                -- un supplément payé par le collaborateur reste à sa charge
  select owner_id, name into v_owner, v_name from public.fret_companies where id = k.company_id;
  if v_owner <> k.profile_id then
    v := least(v, (select balance_fcfa from public.wallets where profile_id = k.profile_id));
    if v <= 0 then return null; end if;
    perform public.wallet_post(k.profile_id, -v, 'entreprise', 'Remboursement rendu à ' || v_name, k.profile_id);
    perform public.wallet_post(v_owner, v, 'entreprise', 'Remboursement — ' || k.label || ' — ' || (select full_name from public.profiles where id = k.profile_id), k.profile_id);
  end if;
  update public.corp_orders set returned_fcfa = returned_fcfa + v where service = k.service and op_id = v_op;
  return null;
end;
$$;
create constraint trigger corp_refund after update on public.carpool_bookings deferrable initially deferred for each row when (new.refunded_fcfa <> old.refunded_fcfa) execute function public.corp_on_refund('covoiturage');
create constraint trigger corp_refund after update on public.bus_bookings deferrable initially deferred for each row when (new.refunded_fcfa <> old.refunded_fcfa or new.total_fcfa <> old.total_fcfa) execute function public.corp_on_refund('autocar');
create constraint trigger corp_refund after update on public.vtc_rides deferrable initially deferred for each row when (new.refunded_fcfa <> old.refunded_fcfa) execute function public.corp_on_refund('vtc');
create constraint trigger corp_refund after update on public.colis_parcels deferrable initially deferred for each row when (new.refunded_fcfa <> old.refunded_fcfa or new.total_fcfa <> old.total_fcfa) execute function public.corp_on_refund('colis');
create constraint trigger corp_refund after update on public.colis_claims deferrable initially deferred for each row when (new.indemnity_fcfa <> old.indemnity_fcfa) execute function public.corp_on_refund('colis');
create constraint trigger corp_refund after update on public.rental_bookings deferrable initially deferred for each row when (new.status <> old.status) execute function public.corp_on_refund('location');
create constraint trigger corp_refund after update on public.tp_passes deferrable initially deferred for each row when (new.status <> old.status) execute function public.corp_on_refund('transports');

-- ========================= ENTREPRISE : ACCORDS =========================
create or replace function public.corp_ask_fret(p_company uuid, p_amount bigint, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or public.corp_role(p_company, auth.uid()) is null then raise exception 'Vous ne faites pas partie de cette entreprise'; end if;
  if p_amount is null or p_amount not between 1000 and 100000000 then raise exception 'Montant de 1 000 à 100 000 000 FCFA'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'Précisez ce qu''il faut transporter'; end if;
  if not public.corp_check(p_company, auth.uid(), 'fret', p_amount) then raise exception 'Ce montant ne demande pas d''accord : vous pouvez expédier directement'; end if;
  perform public.corp_ask(p_company, 'fret', null, 'Fret jusqu''à ' || public.notif_fcfa(p_amount), p_amount, p_reason);
end;
$$;
create or replace function public.corp_decide(p_request uuid, p_accept boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare r public.corp_requests;
begin
  select * into r from public.corp_requests where id = p_request for update;
  if r.id is null or not coalesce(public.corp_role(r.company_id, auth.uid()) in ('proprietaire', 'responsable'), false) then raise exception 'Demande introuvable'; end if;
  if r.profile_id = auth.uid() then raise exception 'Vous ne pouvez pas décider de votre propre demande'; end if;
  if r.status <> 'attente' then raise exception 'Demande déjà traitée'; end if;
  if not p_accept and coalesce(trim(p_note), '') = '' then raise exception 'Indiquez le motif du refus'; end if;
  update public.corp_requests set status = case when p_accept then 'accordee' else 'refusee' end, note = left(trim(p_note), 200), decided_by = auth.uid(), decided_at = now() where id = p_request;
  perform public.notif_send(r.profile_id, 'accord:' || r.id, case when p_accept then 'Accord donné : confirmez sous 48 h' else 'Demande refusée' end, r.label || coalesce('. ' || nullif(trim(p_note), ''), ''), '/entreprise');
end;
$$;
create or replace function public.corp_use(p_request uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r public.corp_requests; v jsonb;
begin
  select * into r from public.corp_requests where id = p_request and profile_id = auth.uid() for update;
  if r.id is null or r.status <> 'accordee' or r.args is null then raise exception 'Accord introuvable ou déjà utilisé'; end if;
  if r.decided_at < now() - interval '48 hours' then raise exception 'Cet accord a plus de 48 h : faites une nouvelle demande'; end if;
  v := public.corp_buy(r.company_id, r.service, r.args, r.reason, r.amount_fcfa);
  update public.corp_requests set status = 'utilisee' where id = p_request;
  return v;
end;
$$;
create or replace function public.corp_request_cancel(p_request uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.corp_requests set status = 'annulee' where id = p_request and profile_id = auth.uid() and status in ('attente', 'accordee');
  if not found then raise exception 'Demande introuvable ou déjà traitée'; end if;
end;
$$;

-- ========================= ENTREPRISE : GESTION ET LECTURE =========================
create or replace function public.corp_rules(p_budget bigint, p_threshold bigint, p_services text[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_budget is not null and p_budget not between 0 and 10000000000 then raise exception 'Budget mensuel de 0 à 10 milliards FCFA'; end if;
  if p_threshold is not null and p_threshold not between 0 and 1000000000 then raise exception 'Seuil de 0 à 1 milliard FCFA'; end if;
  if p_services is null or not p_services <@ array['covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports'] then raise exception 'Service inconnu'; end if;
  update public.fret_companies set monthly_budget_fcfa = p_budget, approval_above_fcfa = p_threshold, services = p_services where owner_id = auth.uid();
  if not found then raise exception 'Enregistrez d''abord votre entreprise'; end if;
end;
$$;
create or replace function public.corp_member_role(p_profile uuid, p_role text) returns void
language plpgsql security definer set search_path = public as $$
declare v uuid; v_name text;
begin
  if p_role is null or p_role not in ('collaborateur', 'responsable') then raise exception 'Fonction inconnue'; end if;
  select id, name into v, v_name from public.fret_companies where owner_id = auth.uid();
  update public.fret_company_members set role = p_role, updated_at = now() where company_id = v and profile_id = p_profile and status <> 'retire';
  if not found then raise exception 'Collaborateur introuvable'; end if;
  perform public.notif_send(p_profile, 'fonction:' || v, v_name || ' : vous êtes ' || p_role, case when p_role = 'responsable' then 'Vous pouvez donner les accords et voir les dépenses' else '' end, '/entreprise');
end;
$$;
create or replace function public.corp_accounts()
returns table (id uuid, name text, rccm text, my_role text, status text, cap_fcfa bigint, spent_fcfa bigint, budget_fcfa bigint, threshold_fcfa bigint, services text[], total_fcfa bigint, balance_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select c.id, c.name, c.rccm, case when c.owner_id = auth.uid() then 'proprietaire' else m.role end, case when c.owner_id = auth.uid() then 'actif' else m.status end, m.monthly_cap_fcfa, public.corp_spent(c.id, auth.uid()),
    case when x.boss then c.monthly_budget_fcfa end, c.approval_above_fcfa, c.services, case when x.boss then public.corp_spent(c.id) end, case when c.owner_id = auth.uid() then (select w.balance_fcfa from public.wallets w where w.profile_id = c.owner_id) end
  from public.fret_companies c left join public.fret_company_members m on m.company_id = c.id and m.profile_id = auth.uid()
  cross join lateral (select c.owner_id = auth.uid() or (m.role = 'responsable' and m.status = 'actif') as boss) x
  where c.owner_id = auth.uid() or m.status in ('invite', 'actif') order by c.owner_id = auth.uid() desc, c.name
$$;
-- Entreprises proposées au moment de payer ce service.
create or replace function public.corp_choices(p_service text) returns table (id uuid, name text, left_fcfa bigint, threshold_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select a.id, a.name, greatest(a.cap_fcfa - a.spent_fcfa, 0), case when a.my_role <> 'proprietaire' then a.threshold_fcfa end from public.corp_accounts() a where a.status = 'actif' and (a.my_role = 'proprietaire' or p_service = any (a.services))
$$;
create or replace function public.corp_people() returns table (profile_id uuid, full_name text, email text, role text, status text, cap_fcfa bigint, spent_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select m.profile_id, p.full_name, u.email::text, m.role, m.status, m.monthly_cap_fcfa, public.corp_spent(c.id, m.profile_id)
  from public.fret_companies c join public.fret_company_members m on m.company_id = c.id and m.status <> 'retire' join public.profiles p on p.id = m.profile_id join auth.users u on u.id = p.id where c.owner_id = auth.uid() order by p.full_name
$$;
create or replace function public.corp_requests_list() returns table (id uuid, company text, mine boolean, can_decide boolean, who text, service text, label text, amount_fcfa bigint, reason text, status text, note text, usable boolean, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select r.id, c.name, r.profile_id = auth.uid(), r.profile_id <> auth.uid() and r.status = 'attente', p.full_name, r.service, r.label, r.amount_fcfa, r.reason, case when r.status = 'accordee' and r.decided_at < now() - interval '48 hours' then 'expiree' else r.status end, r.note,
    r.profile_id = auth.uid() and r.status = 'accordee' and r.args is not null and r.decided_at > now() - interval '48 hours', r.created_at
  from public.corp_requests r join public.fret_companies c on c.id = r.company_id join public.profiles p on p.id = r.profile_id
  where r.profile_id = auth.uid() or public.corp_role(r.company_id, auth.uid()) in ('proprietaire', 'responsable') order by (r.status = 'attente') desc, r.created_at desc limit 60
$$;
-- Toutes les dépenses, Fret compris. Propriétaire et responsables : toute l'entreprise ; collaborateur : les siennes.
create or replace function public.corp_rows(p_company uuid, p_from date, p_to date, p_offset int default 0, p_limit int default 1000)
returns table (paid_at timestamptz, who text, service text, label text, reason text, paid_fcfa bigint, returned_fcfa bigint, cost_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
declare v_role text := public.corp_role(p_company, auth.uid());
begin
  if v_role is null then raise exception 'Vous ne faites pas partie de cette entreprise'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'Période invalide (400 jours au plus)'; end if;
  return query select x.a, p.full_name, x.s, x.l, x.r, x.pd, x.rt, x.pd - x.rt from (
    select o.created_at a, o.profile_id w, o.service s, o.label l, o.reason r, o.paid_fcfa pd, o.returned_fcfa rt, o.op_id i from public.corp_orders o where o.company_id = p_company
    union all select f.paid_at, f.shipper_id, 'fret', 'Fret ' || f.origin || ' → ' || f.destination || ' (' || f.ref || ')', '', f.price_fcfa::bigint, f.refunded_fcfa::bigint, f.id from public.fret_missions f where f.company_id = p_company and f.paid) x
    join public.profiles p on p.id = x.w
  where (v_role <> 'collaborateur' or x.w = auth.uid()) and (x.a at time zone 'Africa/Abidjan')::date between p_from and p_to order by x.a, x.i offset greatest(p_offset, 0) limit least(greatest(p_limit, 1), 1000);
end;
$$;
create or replace function public.corp_totals(p_company uuid, p_from date, p_to date) returns table (service text, who text, orders int, paid_fcfa bigint, returned_fcfa bigint, cost_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$

begin
  if public.corp_role(p_company, auth.uid()) is null then raise exception 'Vous ne faites pas partie de cette entreprise'; end if;
  return query with x as (select o.service s, o.profile_id w, o.paid_fcfa pd, o.returned_fcfa rt, o.created_at a from public.corp_orders o where o.company_id = p_company
      union all select 'fret', f.shipper_id, f.price_fcfa, f.refunded_fcfa, f.paid_at from public.fret_missions f where f.company_id = p_company and f.paid)
  select x.s, p.full_name, count(*)::int, sum(x.pd)::bigint, sum(x.rt)::bigint, sum(x.pd - x.rt)::bigint from x join public.profiles p on p.id = x.w
  where (public.corp_role(p_company, auth.uid()) <> 'collaborateur' or x.w = auth.uid()) and (x.a at time zone 'Africa/Abidjan')::date between p_from and p_to group by x.s, x.w, p.full_name order by 6 desc;
end;
$$;
-- Les anciens messages du compte entreprise mènent à la page commune.
do $$
declare f record; d text;
begin
  for f in select p.oid, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('fret_company_invite', 'fret_company_answer') loop
    d := pg_get_functiondef(f.oid);
    if strpos(d, '''/fret/entreprise''') = 0 then raise exception 'Texte introuvable dans %', f.proname; end if;
    execute replace(replace(d, '''/fret/entreprise''', '''/entreprise'''), 'Expédier du fret payé par l''''entreprise', 'Voyager et expédier au compte de l''''entreprise');
  end loop;
end $$;

-- ========================= CROISSANCE =========================
alter table public.profiles add column promo_ok boolean not null default true;
create table public.growth_campaigns (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[a-z0-9-]{3,30}$'),
  name text not null,
  page text not null default 'accueil',                  -- service mis en avant : page d'arrivée du lien et achats comptés
  audience text not null default 'lien' check (audience in ('lien', 'tous', 'sans_achat', 'inactifs', 'clients', 'role')),
  audience_value text,                                   -- service (clients) ou rôle
  title text not null default '',
  body text not null default '',
  cost_fcfa bigint not null default 0 check (cost_fcfa between 0 and 1000000000),
  status text not null default 'brouillon' check (status in ('brouillon', 'a_valider', 'active', 'refusee', 'terminee')),
  note text,
  author_id uuid not null references public.profiles(id),
  sent int not null default 0,
  started_at timestamptz, ended_at timestamptz,
  created_at timestamptz not null default now()
);
create table public.growth_visits (campaign_id uuid not null references public.growth_campaigns(id), day date not null, visits int not null default 0, primary key (campaign_id, day));
create table public.growth_signups (profile_id uuid primary key references public.profiles(id) on delete cascade, campaign_id uuid not null references public.growth_campaigns(id), created_at timestamptz not null default now());
create index growth_signups_campaign_idx on public.growth_signups (campaign_id);
create table public.growth_sends (campaign_id uuid not null references public.growth_campaigns(id), profile_id uuid not null references public.profiles(id) on delete cascade, sent_at timestamptz not null default now(), primary key (campaign_id, profile_id));
create index growth_sends_profile_idx on public.growth_sends (profile_id, sent_at);
alter table public.growth_campaigns enable row level security; alter table public.growth_visits enable row level security; alter table public.growth_signups enable row level security; alter table public.growth_sends enable row level security;
revoke all on public.growth_campaigns, public.growth_visits, public.growth_signups, public.growth_sends from anon, authenticated;
create index notifications_campaign_idx on public.notifications (topic) where topic like 'campagne:%';

create or replace function public.growth_path(p_page text) returns text language sql immutable set search_path = public as $$
  select case p_page when 'accueil' then '/' when 'covoiturage' then '/covoiturage' when 'autocar' then '/autocar' when 'vtc' then '/vtc' when 'colis' then '/colis' when 'fret' then '/fret' when 'location' then '/location' when 'transports' then '/transports' when 'entreprise' then '/entreprise' end $$;
-- Destinataires possibles : comptes actifs qui acceptent les offres, hors équipe, sans message de campagne depuis 3 jours.
create or replace function public.growth_audience(p_audience text, p_value text) returns setof uuid
language sql stable security definer set search_path = public as $$
  with last as materialized (select o.payer_id, max(o.paid_at) a from public.fin_ops o where p_audience <> 'clients' or o.service = p_value group by o.payer_id)
  select p.id from public.profiles p left join last l on l.payer_id = p.id
  where p.status = 'actif' and p.promo_ok and p.staff_role is null and not exists (select 1 from public.growth_sends s where s.profile_id = p.id and s.sent_at > now() - interval '3 days')
    and case p_audience when 'tous' then true when 'sans_achat' then l.a is null when 'inactifs' then l.a < now() - interval '30 days' when 'clients' then l.a is not null
      when 'role' then exists (select 1 from public.profile_roles r where r.profile_id = p.id and r.role::text = p_value and r.status = 'actif') else false end
$$;
create or replace function public.growth_count(p_audience text, p_value text default null) returns int
language plpgsql stable security definer set search_path = public as $$ begin perform public.pil_check(array['croissance', 'fondateur']); return (select count(*)::int from public.growth_audience(p_audience, p_value)); end; $$;
create or replace function public.growth_save(p_id uuid, p_name text, p_code text, p_page text, p_audience text, p_value text, p_title text, p_body text, p_cost bigint) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; v_value text := nullif(trim(coalesce(p_value, '')), ''); v_code text := lower(trim(coalesce(p_code, ''))); v_title text := trim(coalesce(p_title, '')); v_body text := trim(coalesce(p_body, ''));
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  if length(trim(coalesce(p_name, ''))) not between 3 and 80 then raise exception 'Nom de 3 à 80 caractères'; end if;
  if v_code !~ '^[a-z0-9-]{3,30}$' then raise exception 'Code du lien : 3 à 30 lettres sans accent, chiffres ou tirets'; end if;
  if public.growth_path(p_page) is null then raise exception 'Choisissez la page mise en avant'; end if;
  if p_cost is null or p_cost not between 0 and 1000000000 then raise exception 'Coût de 0 à 1 milliard FCFA'; end if;
  if p_audience is null or p_audience not in ('lien', 'tous', 'sans_achat', 'inactifs', 'clients', 'role') then raise exception 'Choisissez les destinataires'; end if;
  if p_audience = 'clients' and not coalesce(v_value in ('covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports'), false) then raise exception 'Choisissez le service de ces clients'; end if;
  if p_audience = 'role' and not exists (select 1 from public.role_catalog where role::text = v_value) then raise exception 'Choisissez un rôle'; end if;
  if p_audience not in ('clients', 'role') then v_value := null; end if;
  if p_audience = 'lien' then v_title := ''; v_body := '';
  elsif length(v_title) not between 3 and 80 or length(v_body) not between 3 and 300 then raise exception 'Titre de 3 à 80 caractères et message de 3 à 300 caractères'; end if;
  if exists (select 1 from public.growth_campaigns where code = v_code and id is distinct from p_id) then raise exception 'Ce code est déjà pris'; end if;
  if p_id is null then
    insert into public.growth_campaigns (code, name, page, audience, audience_value, title, body, cost_fcfa, author_id) values (v_code, trim(p_name), p_page, p_audience, v_value, v_title, v_body, p_cost, auth.uid()) returning id into v_id;
  else
    update public.growth_campaigns set code = v_code, name = trim(p_name), page = p_page, audience = p_audience, audience_value = v_value, title = v_title, body = v_body, cost_fcfa = p_cost, status = 'brouillon' where id = p_id and status in ('brouillon', 'refusee');
    if not found then raise exception 'Cette campagne ne peut plus être modifiée'; end if;
  end if;
  return v_id;
end;
$$;
create or replace function public.growth_submit(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_name text; r record;
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  update public.growth_campaigns set status = 'a_valider', note = null where id = p_id and status = 'brouillon' returning name into v_name;
  if not found then raise exception 'Campagne introuvable ou déjà envoyée en validation'; end if;
  for r in select id from public.profiles where staff_role = 'fondateur' and status = 'actif' loop perform public.notif_send(r.id, 'campagne-a-valider:' || p_id, 'Campagne à valider', v_name, '/admin/croissance'); end loop;
end;
$$;
create or replace function public.growth_decide(p_id uuid, p_accept boolean, p_note text default null) returns int
language plpgsql security definer set search_path = public as $$
declare c public.growth_campaigns; v_n int := 0;
begin
  perform public.pil_check(array['fondateur']);
  perform pg_advisory_xact_lock(hashtext('growth_send'));
  select * into c from public.growth_campaigns where id = p_id for update;
  if c.id is null or c.status <> 'a_valider' then raise exception 'Campagne introuvable ou déjà traitée'; end if;
  if not p_accept then
    if coalesce(trim(p_note), '') = '' then raise exception 'Indiquez le motif du refus'; end if;
    update public.growth_campaigns set status = 'refusee', note = left(trim(p_note), 200) where id = p_id;
  else
    if c.audience <> 'lien' then
      insert into public.growth_sends (campaign_id, profile_id) select c.id, x from public.growth_audience(c.audience, c.audience_value) x;
      get diagnostics v_n = row_count;
      if v_n = 0 then raise exception 'Aucun destinataire pour le moment : modifiez les destinataires'; end if;
      insert into public.notifications (profile_id, topic, title, body, link) select s.profile_id, 'campagne:' || c.id, c.title, c.body, public.growth_path(c.page) from public.growth_sends s where s.campaign_id = c.id;
    end if;
    update public.growth_campaigns set status = 'active', started_at = now(), sent = v_n, note = null where id = p_id;
  end if;
  perform public.notif_send(c.author_id, 'campagne-decision:' || p_id, case when p_accept then 'Campagne lancée' else 'Campagne refusée' end, c.name || coalesce('. ' || nullif(trim(p_note), ''), ''), '/admin/croissance');
  perform public.log_admin('campagne ' || c.code || case when p_accept then ' lancée, ' || v_n || ' message(s)' else ' refusée' end, null, p_note);
  return v_n;
end;
$$;
create or replace function public.growth_stop(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  update public.growth_campaigns set status = 'terminee', ended_at = now() where id = p_id and status = 'active';
  if not found then raise exception 'Cette campagne n''est pas en cours'; end if;
end;
$$;
create or replace function public.growth_cost(p_id uuid, p_cost bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  if p_cost is null or p_cost not between 0 and 1000000000 then raise exception 'Coût de 0 à 1 milliard FCFA'; end if;
  update public.growth_campaigns set cost_fcfa = p_cost where id = p_id; if not found then raise exception 'Campagne introuvable'; end if;
end;
$$;
-- Ouverture du lien public d'une campagne : compte la visite et renvoie la page d'arrivée.
create or replace function public.growth_visit(p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare c public.growth_campaigns;
begin
  select * into c from public.growth_campaigns where code = lower(trim(coalesce(p_code, ''))) and status in ('active', 'terminee');
  if c.id is null then return null; end if;
  if c.status = 'active' then insert into public.growth_visits values (c.id, public.pil_day(now()), 1) on conflict (campaign_id, day) do update set visits = growth_visits.visits + 1; end if;
  return public.growth_path(c.page);
end;
$$;
-- Inscription venue d'une campagne. Un problème ici ne doit jamais empêcher une inscription.
create or replace function public.growth_on_signup() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.growth_signups (profile_id, campaign_id) select new.id, c.id from auth.users u join public.growth_campaigns c on c.code = u.raw_user_meta_data->>'src' and c.status = 'active' where u.id = new.id;
  return null;
exception when others then return null;
end;
$$;
create trigger growth_signup after insert on public.profiles for each row execute function public.growth_on_signup();
create or replace function public.growth_promo(p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$ begin if auth.uid() is null then raise exception 'Connexion requise'; end if; update public.profiles set promo_ok = coalesce(p_ok, false) where id = auth.uid(); end; $$;

-- Résultats : achats dans les 14 jours après le message, et achats des inscrits venus du lien. Des chiffres seulement, jamais de noms.
create or replace function public.growth_list()
returns table (id uuid, code text, name text, page text, audience text, audience_value text, title text, body text, cost_fcfa bigint, status text, note text, author text, created_at timestamptz, started_at timestamptz,
  sent int, read_count int, buyers int, volume_fcfa bigint, visits int, signups int, new_buyers int, new_volume_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  return query with o as materialized (select x.payer_id, x.service, x.paid_at, x.paid - x.refunded net from public.fin_ops x)
  select c.id, c.code, c.name, c.page, c.audience, c.audience_value, c.title, c.body, c.cost_fcfa, c.status, c.note, p.full_name, c.created_at, c.started_at, c.sent,
    (select count(*)::int from public.notifications n where n.topic = 'campagne:' || c.id and n.read_at is not null), a.b, a.v,
    (select coalesce(sum(v.visits), 0)::int from public.growth_visits v where v.campaign_id = c.id), (select count(*)::int from public.growth_signups g where g.campaign_id = c.id), z.b, z.v
  from public.growth_campaigns c join public.profiles p on p.id = c.author_id
  cross join lateral (select count(distinct o.payer_id)::int b, coalesce(sum(o.net), 0)::bigint v from public.growth_sends s join o on o.payer_id = s.profile_id and o.paid_at between s.sent_at and s.sent_at + interval '14 days' and (c.page in ('accueil', 'entreprise') or o.service = c.page) where s.campaign_id = c.id) a
  cross join lateral (select count(distinct o.payer_id)::int b, coalesce(sum(o.net), 0)::bigint v from public.growth_signups g join o on o.payer_id = g.profile_id where g.campaign_id = c.id) z
  order by array_position(array['a_valider', 'brouillon', 'refusee', 'active', 'terminee'], c.status), c.created_at desc limit 100;
end;
$$;
create or replace function public.growth_overview(p_from date, p_to date) returns table (new_accounts int, from_campaigns int, activated int, buyers int, first_buyers int, inactive int, promo_off int, cities jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['croissance', 'fondateur']); perform public.pil_period(p_from, p_to);
  return query with b as materialized (select o.payer_id, min(public.pil_day(o.paid_at)) f, max(o.paid_at) l, bool_or(public.pil_day(o.paid_at) between p_from and p_to) i from public.fin_ops o group by o.payer_id),
    n as materialized (select p.id from public.profiles p where public.pil_day(p.created_at) between p_from and p_to)
  select (select count(*)::int from n), (select count(*)::int from n join public.growth_signups g on g.profile_id = n.id), (select count(*)::int from n join b on b.payer_id = n.id), (select count(*)::int from b where i), (select count(*)::int from b where f between p_from and p_to),
    (select count(*)::int from b where l < now() - interval '30 days'), (select count(*)::int from public.profiles where not promo_ok),
    (select coalesce(jsonb_agg(jsonb_build_object('city', y.c, 'accounts', y.n, 'buyers', y.k) order by y.n desc, y.c), '[]') from (select coalesce(initcap(nullif(trim(p.city), '')), 'Non indiquée') c, count(*) n, count(b.payer_id) k from public.profiles p left join b on b.payer_id = p.id group by 1 order by 2 desc, 1 limit 10) y);
end;
$$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'corp\_%' or p.proname like 'growth\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('corp_month', 'corp_spent', 'corp_role', 'corp_check', 'corp_ask', 'corp_texts', 'corp_label', 'corp_run', 'corp_cost', 'corp_buy', 'corp_on_refund', 'growth_path', 'growth_audience', 'growth_on_signup') then
      execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
grant execute on function public.growth_visit(text) to anon;
