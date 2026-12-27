-- Lot 19 — Pilotage : tableaux de bord, Finance, Fondateur, paiements par l'équipe, messages de l'équipe.
-- Accès : Admin gère les services ; Finance et Fondateur sont séparés de l'Admin (décision de Moussa) ; Croissance voit les tableaux de bord.
-- Hypothèses à valider : la Finance dote un budget, l'Admin paie des utilisateurs dans la limite de ce budget, personne ne se paie lui-même ;
-- 10 millions FCFA au plus par paiement ; le résultat d'une opération compte le jour où elle se termine.

-- ========================= ACCÈS =========================
-- L'équipe Finance et Croissance passe par des fonctions qui ne donnent que des chiffres : elle ne lit plus les dossiers des clients.
create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$ select public.is_moderator() $$;
create or replace function public.pil_role() returns text
language sql stable security definer set search_path = public as $$ select public.staff_role_of(auth.uid())::text $$;
create or replace function public.pil_check(p_roles text[]) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not coalesce(public.staff_role_of(auth.uid())::text = any (p_roles), false) then
    raise exception '%', case p_roles when array['fondateur'] then 'Réservé au Fondateur' when array['finance', 'fondateur'] then 'Réservé à la Finance' else 'Réservé à l''équipe Transvia' end;
  end if;
end;
$$;
-- Chacun ne lit que son propre Wallet ; la Finance passe par fin_journal().
drop policy wallets_select on public.wallets; create policy wallets_select on public.wallets for select to authenticated using (profile_id = auth.uid());
drop policy wallet_entries_select on public.wallet_entries; create policy wallet_entries_select on public.wallet_entries for select to authenticated using (profile_id = auth.uid());

-- ========================= BUDGET DE L'ÉQUIPE =========================
create table public.fin_moves (                         -- montant signé : ce que l'écriture change au budget
  id bigint generated always as identity primary key,
  kind text not null check (kind in ('dotation', 'paiement')),
  amount_fcfa bigint not null check (amount_fcfa <> 0),
  profile_id uuid references public.profiles(id),
  reason text not null,
  author_id uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  check ((kind = 'paiement') = (profile_id is not null))
);
create index fin_moves_at_idx on public.fin_moves (created_at);
create index fin_moves_profile_idx on public.fin_moves (profile_id);
create index wallet_entries_at_idx on public.wallet_entries (created_at);
create trigger fin_moves_immutable before update or delete on public.fin_moves for each row execute function public.wallet_entries_immutable();
-- Ajustements d'avant ce lot : repris, avec la dotation correspondante.
insert into public.fin_moves (kind, amount_fcfa, reason, created_at) select 'dotation', sum(amount_fcfa), 'Reprise des ajustements antérieurs au budget', min(created_at) from public.wallet_entries where kind = 'ajustement_equipe' and label like 'Équipe : %' having sum(amount_fcfa) <> 0;
insert into public.fin_moves (kind, amount_fcfa, profile_id, reason, author_id, created_at) select 'paiement', -amount_fcfa, profile_id, substr(label, 10), created_by, created_at from public.wallet_entries where kind = 'ajustement_equipe' and label like 'Équipe : %' order by id;
create table public.team_messages (
  id bigint generated always as identity primary key,
  author_id uuid not null references public.profiles(id),
  target text not null,
  title text not null,
  body text not null,
  sent int not null default 0,
  created_at timestamptz not null default now()
);
alter table public.fin_moves enable row level security; alter table public.team_messages enable row level security;
revoke all on public.fin_moves, public.team_messages from anon, authenticated;

create or replace function public.fin_budget() returns bigint
language sql stable security definer set search_path = public as $$ select coalesce(sum(amount_fcfa), 0)::bigint from public.fin_moves $$;
create or replace function public.fin_fund(p_amount bigint, p_reason text) returns bigint
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['finance', 'fondateur']);
  if p_amount is null or p_amount = 0 or abs(p_amount) > 100000000 then raise exception 'Montant de 1 à 100 000 000 FCFA'; end if;
  if length(trim(coalesce(p_reason, ''))) not between 3 and 200 then raise exception 'Motif obligatoire (3 à 200 caractères)'; end if;
  perform pg_advisory_xact_lock(hashtext('fin_budget'));
  if public.fin_budget() + p_amount < 0 then raise exception 'Reprise impossible : il reste % FCFA dans le budget', public.fin_budget(); end if;
  insert into public.fin_moves (kind, amount_fcfa, reason, author_id) values ('dotation', p_amount, trim(p_reason), auth.uid());
  perform public.log_admin(case when p_amount > 0 then 'budget équipe doté de ' else 'budget équipe repris de ' end || abs(p_amount), null, p_reason);
  return public.fin_budget();
end;
$$;
-- Montant négatif : reprise d'un versement fait par erreur, qui revient au budget.
create or replace function public.wallet_adjust(p_profile uuid, p_amount bigint, p_reason text) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_balance bigint;
begin
  perform public.pil_check(array['admin', 'fondateur']);
  if coalesce(trim(p_reason), '') = '' then raise exception 'Motif obligatoire'; end if;
  if p_amount is null or p_amount = 0 or abs(p_amount) > 10000000 then raise exception 'Montant de 1 à 10 000 000 FCFA'; end if;
  if p_profile = auth.uid() then raise exception 'Vous ne pouvez pas vous payer vous-même'; end if;
  perform pg_advisory_xact_lock(hashtext('fin_budget'));
  if public.fin_budget() < p_amount then raise exception 'Budget insuffisant : il reste % FCFA. Demandez une dotation à la Finance', public.fin_budget(); end if;
  if p_amount < 0 and (select balance_fcfa from public.wallets where profile_id = p_profile) < -p_amount then raise exception 'Le solde de cette personne est inférieur à la reprise'; end if;
  v_balance := public.wallet_post(p_profile, p_amount, 'ajustement_equipe', 'Équipe : ' || left(trim(p_reason), 200), auth.uid());
  insert into public.fin_moves (kind, amount_fcfa, profile_id, reason, author_id) values ('paiement', -p_amount, p_profile, left(trim(p_reason), 200), auth.uid());
  perform public.notif_send(p_profile, 'versement:' || clock_timestamp(), case when p_amount > 0 then 'Transvia vous a versé ' else 'Transvia a repris ' end || public.notif_fcfa(abs(p_amount)), trim(p_reason), '/wallet');
  perform public.log_admin('ajustement wallet ' || p_amount, p_profile, p_reason);
  return v_balance;
end;
$$;
create or replace function public.fin_pay(p_email text, p_amount bigint, p_reason text) returns text
language plpgsql security definer set search_path = public as $$
declare v_who uuid; v_name text;
begin
  perform public.pil_check(array['admin', 'fondateur']);
  select p.id, coalesce(nullif(p.full_name, ''), u.email::text) into v_who, v_name from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = lower(trim(p_email));
  if v_who is null then raise exception 'Aucun compte avec cet e-mail'; end if;
  perform public.wallet_adjust(v_who, p_amount, p_reason);
  return v_name;
end;
$$;
create or replace function public.fin_moves_list(p_limit int default 50) returns table (id bigint, kind text, amount_fcfa bigint, who text, email text, reason text, author text, created_at timestamptz, budget_after bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'finance', 'fondateur']);
  return query select f.id, f.kind, f.amount_fcfa, p.full_name, u.email::text, f.reason, a.full_name, f.created_at, f.after
  from (select x.*, sum(x.amount_fcfa) over (order by x.id)::bigint as after from public.fin_moves x) f left join public.profiles p on p.id = f.profile_id left join auth.users u on u.id = f.profile_id left join public.profiles a on a.id = f.author_id
  order by f.id desc limit least(greatest(p_limit, 1), 500);
end;
$$;
create or replace function public.fin_budget_left() returns bigint
language plpgsql stable security definer set search_path = public as $$ begin perform public.pil_check(array['admin', 'finance', 'fondateur']); return public.fin_budget(); end; $$;

-- ========================= UNE LIGNE PAR OPÉRATION PAYÉE, TOUS SERVICES =========================
-- paid : payé par le client (hors caution) ; held : encore gardé par Transvia (caution comprise) ; margin : ce qui reste à Transvia une fois l'opération finie.
create view public.fin_ops with (security_invoker = true) as
with colis as (
  select c.*, c.company_net_fcfa + coalesce((select sum(l.courier_net_fcfa + l.relay_net_fcfa) from public.colis_legs l where l.parcel_id = c.id), 0)::int as partners,
         coalesce((select sum(k.indemnity_fcfa) from public.colis_claims k where k.parcel_id = c.id), 0)::int as indemnity
  from public.colis_parcels c)
select 'covoiturage'::text as service, b.id, b.passenger_id as payer_id, coalesce(b.from_city, t.origin) || ' → ' || coalesce(b.to_city, t.destination) as route, b.created_at as paid_at,
       case when b.status in ('en_attente', 'confirmee') then null else coalesce(b.decided_at, b.created_at) end as closed_at, case when b.status in ('en_attente', 'confirmee') then 'en_cours' when b.status = 'terminee' then 'termine' else 'annule' end as state,
       b.amount_fcfa as paid, b.refunded_fcfa as refunded, b.driver_net_fcfa as partners, case when b.status in ('en_attente', 'confirmee') then b.amount_fcfa else 0 end as held,
       case when b.status in ('en_attente', 'confirmee') then 0 else b.amount_fcfa - b.refunded_fcfa - b.driver_net_fcfa end as margin
  from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id
union all
select 'autocar', b.id, b.passenger_id, d.origin || ' → ' || d.destination, b.created_at, case when x.open then null else b.updated_at end, case when x.open then 'en_cours' when b.status in ('annule', 'annule_compagnie') then 'annule' else 'termine' end,
       b.total_fcfa, b.refunded_fcfa, b.company_net_fcfa, case when x.open then b.total_fcfa else 0 end, case when x.open then 0 else b.total_fcfa - b.refunded_fcfa - b.company_net_fcfa end
  from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id cross join lateral (select b.refunded_fcfa + b.company_net_fcfa + b.commission_fcfa = 0 and b.total_fcfa > 0 as open) x
union all
select 'vtc', r.id, r.passenger_id, r.pickup || ' → ' || r.dropoff, r.created_at, case when x.open then null else coalesce(r.ended_at, r.updated_at) end, case when x.open then 'en_cours' when r.status = 'terminee' then 'termine' else 'annule' end,
       r.price_fcfa, r.refunded_fcfa, r.driver_net_fcfa + r.fleet_net_fcfa, case when x.open then r.price_fcfa else 0 end, case when x.open then 0 else r.price_fcfa - r.refunded_fcfa - r.driver_net_fcfa - r.fleet_net_fcfa end
  from public.vtc_rides r cross join lateral (select r.status in ('demande', 'acceptee', 'arrivee', 'en_cours') as open) x
union all
select 'colis', c.id, c.sender_id, d.origin || ' → ' || d.destination, c.created_at, case when x.open then null else c.updated_at end, case when x.open then 'en_cours' when c.status = 'livre' then 'termine' else 'annule' end,
       c.total_fcfa, c.refunded_fcfa + c.indemnity, c.partners, case when x.open then c.total_fcfa - c.refunded_fcfa - c.partners else 0 end, case when x.open then 0 else c.total_fcfa - c.refunded_fcfa - c.partners end - c.indemnity
  from colis c join public.bus_departures d on d.id = c.departure_id cross join lateral (select c.status not in ('livre', 'annule') as open) x
union all
select 'fret', m.id, m.payer_id, m.origin || ' → ' || m.destination, coalesce(m.paid_at, m.created_at), case when x.open then null else coalesce(m.ended_at, m.updated_at) end, case when x.open then 'en_cours' when m.status = 'livree' then 'termine' else 'annule' end,
       m.price_fcfa, m.refunded_fcfa, m.driver_net_fcfa, case when x.open then m.price_fcfa else 0 end, case when x.open then 0 else m.price_fcfa - m.refunded_fcfa - m.driver_net_fcfa end
  from public.fret_missions m cross join lateral (select m.held or m.status in ('disponible', 'acceptee', 'en_cours') as open) x where m.paid
union all
select 'location', b.id, b.renter_id, v.city, b.created_at, case when x.open then null else b.updated_at end, case when x.open then 'en_cours' when b.status = 'terminee' then 'termine' else 'annule' end,
       b.rental_fcfa, b.rental_refund_fcfa, b.owner_net_fcfa, case when x.open then b.rental_fcfa + b.deposit_fcfa else 0 end, case when x.open then 0 else b.rental_fcfa - b.rental_refund_fcfa - b.owner_net_fcfa end
  from public.rental_bookings b join public.rental_vehicles v on v.id = b.vehicle_id cross join lateral (select b.status in ('demandee', 'acceptee', 'en_cours', 'litige') as open) x
union all
select 'transports', p.id, p.holder_id, n.name || coalesce(' ' || l.code, ''), p.created_at, case when x.open then null else least(p.valid_from::timestamptz, now()) end, case when x.open then 'en_cours' when p.status = 'rembourse' then 'annule' else 'termine' end,
       p.price_fcfa, case when p.status = 'rembourse' then p.price_fcfa else 0 end, p.net_fcfa, case when x.open then p.price_fcfa else 0 end, case when p.settled then p.price_fcfa - p.net_fcfa else 0 end
  from public.tp_passes p join public.tp_operators n on n.profile_id = p.operator_id left join public.tp_lines l on l.id = p.line_id cross join lateral (select not p.settled and p.status <> 'rembourse' as open) x;
revoke all on public.fin_ops from anon, authenticated;

create or replace function public.pil_day(p_at timestamptz) returns date language sql immutable set search_path = public as $$ select (p_at at time zone 'Africa/Abidjan')::date $$;
create or replace function public.pil_period(p_from date, p_to date) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'fondateur', 'finance', 'croissance']);
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 400 then raise exception 'Période invalide (400 jours au plus)'; end if;
end;
$$;

-- ========================= TABLEAUX DE BORD =========================
create or replace function public.pil_services(p_from date, p_to date)
returns table (service text, orders int, volume_fcfa bigint, done int, cancelled int, running int, refunded_fcfa bigint, partners_fcfa bigint, margin_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_period(p_from, p_to);
  return query
  select s.s, count(*) filter (where public.pil_day(o.paid_at) between p_from and p_to)::int, coalesce(sum(o.paid) filter (where public.pil_day(o.paid_at) between p_from and p_to), 0)::bigint,
    count(*) filter (where o.state = 'termine' and public.pil_day(o.closed_at) between p_from and p_to)::int, count(*) filter (where o.state = 'annule' and public.pil_day(o.closed_at) between p_from and p_to)::int, count(*) filter (where o.state = 'en_cours')::int,
    coalesce(sum(o.refunded) filter (where public.pil_day(o.closed_at) between p_from and p_to), 0)::bigint, coalesce(sum(o.partners) filter (where public.pil_day(o.closed_at) between p_from and p_to), 0)::bigint, coalesce(sum(o.margin) filter (where public.pil_day(o.closed_at) between p_from and p_to), 0)::bigint
  from unnest(array['covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports']) with ordinality s(s, n) left join public.fin_ops o on o.service = s.s group by s.s, s.n order by s.n;
end;
$$;
create or replace function public.pil_days(p_from date, p_to date, p_service text default null) returns table (day date, orders int, volume_fcfa bigint, margin_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_period(p_from, p_to);
  return query with o as materialized (select public.pil_day(x.paid_at) d1, public.pil_day(x.closed_at) d2, x.paid, x.margin from public.fin_ops x where p_service is null or x.service = p_service)
  select g::date, (select count(*)::int from o where d1 = g::date), (select coalesce(sum(paid), 0)::bigint from o where d1 = g::date), (select coalesce(sum(margin), 0)::bigint from o where d2 = g::date) from generate_series(p_from, p_to, interval '1 day') g;
end;
$$;
create or replace function public.pil_routes(p_from date, p_to date, p_service text default null) returns table (service text, route text, orders int, volume_fcfa bigint, cancelled int)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_period(p_from, p_to);
  return query select o.service, o.route, count(*)::int, sum(o.paid)::bigint, count(*) filter (where o.state = 'annule')::int from public.fin_ops o
  where public.pil_day(o.paid_at) between p_from and p_to and (p_service is null or o.service = p_service) group by o.service, o.route order by 4 desc, 2 limit 15;
end;
$$;
-- back : clients de la période qui avaient déjà acheté avant.
create or replace function public.pil_people(p_from date, p_to date) returns table (accounts int, new_accounts int, verified int, buyers int, back int, blocked int, roles jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_period(p_from, p_to);
  return query with b as (select o.payer_id, min(public.pil_day(o.paid_at)) f, bool_or(public.pil_day(o.paid_at) between p_from and p_to) i from public.fin_ops o group by o.payer_id)
  select (select count(*)::int from public.profiles), (select count(*)::int from public.profiles where public.pil_day(created_at) between p_from and p_to), (select count(*)::int from public.profiles where id_verified),
    (select count(*)::int from b where i), (select count(*)::int from b where i and f < p_from), (select count(*)::int from public.profiles where status = 'bloque'),
    (select coalesce(jsonb_agg(jsonb_build_object('role', c.role, 'active', (select count(*) from public.profile_roles r where r.role = c.role and r.status = 'actif'), 'waiting', (select count(*) from public.profile_roles r where r.role = c.role and r.status = 'en_attente')) order by c.sort_order), '[]') from public.role_catalog c);
end;
$$;
-- Situations à regarder : ce ne sont pas des preuves de fraude.
create or replace function public.pil_alerts() returns table (kind text, email text, full_name text, detail text)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'fondateur']);
  return query
  with a as (
    select 'telephone' k, p.id, 'Même téléphone que ' || (x.n - 1) || ' autre(s) compte(s)' d, x.n::bigint w from public.profiles p
      join (select right(regexp_replace(phone, '[^0-9]', '', 'g'), 10) t, count(*) n from public.profiles where length(regexp_replace(phone, '[^0-9]', '', 'g')) >= 8 group by 1 having count(*) > 1) x on x.t = right(regexp_replace(p.phone, '[^0-9]', '', 'g'), 10)
    union all select 'annulations', o.payer_id, count(*) || ' opérations annulées en 30 jours', count(*) from public.fin_ops o where o.state = 'annule' and o.closed_at > now() - interval '30 days' group by o.payer_id having count(*) >= 5
    union all select 'recharges', e.profile_id, count(*) || ' recharges le ' || to_char(public.pil_day(e.created_at), 'DD/MM') || ', total ' || public.notif_fcfa(sum(e.amount_fcfa)::bigint), sum(e.amount_fcfa)::bigint from public.wallet_entries e
      where e.kind = 'recharge_simulee' and e.created_at > now() - interval '30 days' group by e.profile_id, public.pil_day(e.created_at) having count(*) >= 5
    union all select 'litiges', z.who, count(*) || ' signalements ou litiges confirmés en 6 mois', count(*) from (select i.target_id who from public.sec_incidents i where i.status = 'confirme' and i.decided_at > now() - interval '6 months'
      union all select m.carrier_id from public.fret_claims k join public.fret_missions m on m.id = k.mission_id where k.by_shipper and k.status = 'accepte' and k.decided_at > now() - interval '6 months') z group by z.who having count(*) >= 2)
  select a.k, u.email::text, p.full_name, a.d from a join public.profiles p on p.id = a.id join auth.users u on u.id = p.id order by a.k, a.w desc limit 100;
end;
$$;

-- ========================= FINANCE =========================
-- Contrôle : argent entré + versements de l'équipe = Wallets + argent gardé + marge de Transvia. L'écart doit être 0.
create or replace function public.fin_overview()
returns table (recharged_fcfa bigint, team_paid_fcfa bigint, wallets_fcfa bigint, held_fcfa bigint, margin_fcfa bigint, result_fcfa bigint, budget_fcfa bigint, insurance_fcfa bigint, gap_fcfa bigint, entries_gap_fcfa bigint, held jsonb)
language plpgsql stable security definer set search_path = public as $$
declare v_in bigint; v_team bigint; v_w bigint; v_h bigint; v_m bigint; v_e bigint; v_ins bigint; v_j jsonb;
begin
  perform public.pil_check(array['finance', 'fondateur']);
  select coalesce(sum(amount_fcfa) filter (where kind = 'recharge_simulee'), 0), coalesce(sum(amount_fcfa), 0) into v_in, v_e from public.wallet_entries;
  select coalesce(-sum(amount_fcfa), 0) into v_team from public.fin_moves where kind = 'paiement';
  select coalesce(sum(balance_fcfa), 0) into v_w from public.wallets;
  select coalesce(sum(x.h), 0), coalesce(sum(x.m), 0), coalesce(jsonb_agg(jsonb_build_object('service', x.service, 'held', x.h, 'orders', x.n, 'margin', x.m) order by x.h desc, x.service), '[]') into v_h, v_m, v_j
    from (select o.service, sum(o.held)::bigint h, sum(o.margin)::bigint m, count(*) filter (where o.held > 0) n from public.fin_ops o group by o.service) x;
  select coalesce(sum(p.insurance_fcfa), 0) into v_ins from public.colis_parcels p where p.status = 'livre';
  return query select v_in, v_team, v_w, v_h, v_m, v_m - v_team, public.fin_budget(), v_ins, v_in + v_team - v_w - v_h - v_m, v_w - v_e, v_j;
end;
$$;
create or replace function public.fin_flows(p_from date, p_to date) returns table (kind text, entries int, amount_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['finance', 'fondateur']); perform public.pil_period(p_from, p_to);
  return query select e.kind::text, count(*)::int, sum(e.amount_fcfa)::bigint from public.wallet_entries e where public.pil_day(e.created_at) between p_from and p_to group by e.kind order by e.kind;
end;
$$;
create or replace function public.fin_journal(p_from date, p_to date, p_kind text default null, p_query text default null, p_after bigint default 0, p_limit int default 1000)
returns table (id bigint, created_at timestamptz, who text, email text, kind text, label text, amount_fcfa bigint, balance_after bigint, author text)
language plpgsql stable security definer set search_path = public as $$
declare q text := lower(trim(coalesce(p_query, '')));
begin
  perform public.pil_check(array['finance', 'fondateur']); perform public.pil_period(p_from, p_to);
  return query select e.id, e.created_at, p.full_name, u.email::text, e.kind::text, e.label, e.amount_fcfa, e.balance_after, case when e.created_by is distinct from e.profile_id then a.full_name end
  from public.wallet_entries e join public.profiles p on p.id = e.profile_id join auth.users u on u.id = p.id left join public.profiles a on a.id = e.created_by
  where e.id > p_after and public.pil_day(e.created_at) between p_from and p_to and (p_kind is null or e.kind::text = p_kind) and (q = '' or strpos(lower(p.full_name || ' ' || u.email::text || ' ' || e.label), q) > 0)
  order by e.id limit least(greatest(p_limit, 1), 1000);
end;
$$;
create or replace function public.fin_top_wallets() returns table (who text, email text, balance_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['finance', 'fondateur']);
  return query select p.full_name, u.email::text, w.balance_fcfa from public.wallets w join public.profiles p on p.id = w.profile_id join auth.users u on u.id = p.id where w.balance_fcfa > 0 order by w.balance_fcfa desc limit 10;
end;
$$;

-- ========================= FONDATEUR : ÉQUIPE =========================
create or replace function public.team_list() returns table (id uuid, full_name text, email text, staff_role text, me boolean, last_action timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['fondateur']);
  return query select p.id, p.full_name, u.email::text, p.staff_role::text, p.id = auth.uid(), (select max(l.created_at) from public.admin_log l where l.actor_id = p.id)
  from public.profiles p join auth.users u on u.id = p.id where p.staff_role is not null order by array_position(array['fondateur', 'admin', 'finance', 'croissance'], p.staff_role::text), p.full_name;
end;
$$;
-- p_role null : la personne quitte l'équipe. Personne ne change son propre accès : il reste donc toujours un Fondateur.
create or replace function public.team_set(p_email text, p_role text) returns text
language plpgsql security definer set search_path = public as $$
declare p public.profiles; v_name text; v_label text;
begin
  perform public.pil_check(array['fondateur']);
  perform pg_advisory_xact_lock(hashtext('team_set'));
  perform public.pil_check(array['fondateur']);                                   -- accès peut-être retiré pendant l'attente
  if p_role is not null and p_role not in ('admin', 'fondateur', 'finance', 'croissance') then raise exception 'Accès inconnu'; end if;
  select x.* into p from auth.users u join public.profiles x on x.id = u.id where lower(u.email) = lower(trim(p_email)) for update of x;
  if p.id is null then raise exception 'Aucun compte avec cet e-mail : la personne doit d''abord s''inscrire'; end if;
  if p.id = auth.uid() then raise exception 'Vous ne pouvez pas changer votre propre accès'; end if;
  if p.status <> 'actif' then raise exception 'Ce compte est bloqué'; end if;
  if p.staff_role::text is not distinct from p_role then raise exception '%', case when p_role is null then 'Cette personne n''est pas dans l''équipe' else 'Cette personne a déjà cet accès' end; end if;
  update public.profiles set staff_role = p_role::staff_role where id = p.id;
  v_name := coalesce(nullif(p.full_name, ''), trim(p_email)); v_label := case p_role when 'admin' then 'Admin' when 'fondateur' then 'Fondateur' when 'finance' then 'Finance' when 'croissance' then 'Croissance' end;
  perform public.notif_send(p.id, 'equipe', case when p_role is null then 'Vous ne faites plus partie de l''équipe Transvia' else 'Accès équipe Transvia : ' || v_label end, '', case when p_role is null then '/compte' else '/admin/pilotage' end);
  perform public.log_admin('accès équipe ' || coalesce(p.staff_role::text, 'aucun') || ' → ' || coalesce(p_role, 'aucun'), p.id, null);
  return v_name;
end;
$$;

-- ========================= MESSAGES DE L'ÉQUIPE =========================
create or replace function public.team_send(p_target text, p_value text, p_title text, p_body text) returns int
language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_n int; v_label text; v_who uuid; v_title text := trim(coalesce(p_title, '')); v_body text := trim(coalesce(p_body, ''));
begin
  perform public.pil_check(array['admin', 'fondateur']);
  if length(v_title) not between 3 and 80 then raise exception 'Titre de 3 à 80 caractères'; end if;
  if length(v_body) not between 3 and 300 then raise exception 'Message de 3 à 300 caractères'; end if;
  if p_target = 'personne' then
    select id, email::text into v_who, v_label from auth.users where lower(email) = lower(trim(p_value));
    if v_who is null then raise exception 'Aucun compte avec cet e-mail'; end if;
    if v_who = auth.uid() then raise exception 'C''est votre propre compte'; end if;
  elsif p_target = 'role' then
    select label into v_label from public.role_catalog where role::text = p_value;
    if v_label is null then raise exception 'Choisissez un rôle'; end if;
  elsif p_target = 'tous' then v_label := 'Tous les utilisateurs';
  else raise exception 'Choisissez un destinataire'; end if;
  perform pg_advisory_xact_lock(hashtext('team_send'));
  if exists (select 1 from public.team_messages where target = v_label and title = v_title and body = v_body and created_at > now() - interval '10 minutes') then raise exception 'Ce message vient déjà d''être envoyé'; end if;
  insert into public.team_messages (author_id, target, title, body) values (auth.uid(), v_label, v_title, v_body) returning id into v_id;
  insert into public.notifications (profile_id, topic, title, body, link)
  select p.id, 'message-equipe:' || v_id, 'Transvia : ' || v_title, v_body, '/notifications' from public.profiles p
  where p.id <> auth.uid() and case p_target when 'personne' then p.id = v_who when 'role' then exists (select 1 from public.profile_roles r where r.profile_id = p.id and r.role::text = p_value and r.status = 'actif') else p.status = 'actif' end;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Aucun destinataire pour ce choix'; end if;
  update public.team_messages set sent = v_n where id = v_id;
  perform public.log_admin('message envoyé à ' || v_n || ' personne(s)', v_who, v_label || ' : ' || v_title);
  return v_n;
end;
$$;
create or replace function public.team_messages_list() returns table (id bigint, author text, target text, title text, body text, sent int, read_count int, created_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'fondateur']);
  return query select m.id, p.full_name, m.target, m.title, m.body, m.sent, (select count(*)::int from public.notifications n where n.topic = 'message-equipe:' || m.id and n.read_at is not null), m.created_at
  from public.team_messages m join public.profiles p on p.id = m.author_id order by m.id desc limit 30;
end;
$$;
create index notifications_team_idx on public.notifications (topic) where topic like 'message-equipe:%';

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'pil\_%' or p.proname like 'fin\_%' or p.proname like 'team\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('pil_check', 'pil_day', 'pil_period', 'fin_budget') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
