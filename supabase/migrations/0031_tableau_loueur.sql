-- Lot 25 — Tableau de bord du loueur : gains, occupation, calendrier et dates bloquées. Bilan de l'année pour le locataire.

-- Dates où le propriétaire garde son véhicule pour lui (usage personnel, réparation…).
create table public.rental_blocks (
  id uuid primary key default gen_random_uuid(),
  vehicle_id uuid not null references public.rental_vehicles(id),
  start_date date not null,
  end_date date not null,
  note text not null default '' check (length(note) <= 80),
  created_at timestamptz not null default now(),
  check (end_date >= start_date)
);
create index rental_blocks_vehicle_idx on public.rental_blocks (vehicle_id, start_date, end_date);

create or replace function public.rental_is_busy(p_vehicle uuid, p_start date, p_end date) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.rental_bookings b where b.vehicle_id = p_vehicle
    and b.status in ('demandee', 'acceptee', 'en_cours', 'litige')
    -- un véhicule non rendu à la date prévue reste occupé jusqu'à son retour effectif
    and b.start_date <= p_end
    and (case when b.status in ('en_cours', 'litige') then greatest(b.end_date, public.rental_today()) else b.end_date end) >= p_start)
    or exists (select 1 from public.rental_blocks k where k.vehicle_id = p_vehicle and k.start_date <= p_end and k.end_date >= p_start)
$$;

create or replace function public.rental_block_add(p_vehicle uuid, p_start date, p_end date, p_note text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_start is null or p_end is null or p_start < public.rental_today() or p_end < p_start then raise exception 'Dates invalides'; end if;
  if p_end > public.rental_today() + 365 then raise exception 'Un an à l''avance au maximum'; end if;
  if length(trim(coalesce(p_note, ''))) > 80 then raise exception 'Raison : 80 caractères au maximum'; end if;
  perform public.rental_sweep();
  -- même verrou que la réservation : une demande ne peut pas arriver pendant le blocage
  perform 1 from public.rental_vehicles where id = p_vehicle and owner_id = auth.uid() and status <> 'retiree' for update;
  if not found then raise exception 'Véhicule introuvable'; end if;
  if exists (select 1 from public.rental_blocks where vehicle_id = p_vehicle and start_date <= p_end and end_date >= p_start) then raise exception 'Ces dates sont déjà bloquées en partie'; end if;
  if public.rental_is_busy(p_vehicle, p_start, p_end) then raise exception 'Une location ou une demande existe sur ces dates : répondez-y d''abord'; end if;
  if (select count(*) from public.rental_blocks where vehicle_id = p_vehicle and end_date >= public.rental_today()) >= 30 then raise exception 'Trente périodes bloquées au maximum par véhicule'; end if;
  insert into public.rental_blocks (vehicle_id, start_date, end_date, note) values (p_vehicle, p_start, p_end, trim(coalesce(p_note, ''))) returning id into v_id;
  return v_id;
end;
$$;

-- Un blocage déjà commencé s'arrête hier : les jours passés restent justes dans le calcul de l'occupation.
create or replace function public.rental_block_remove(p_block uuid) returns void
language plpgsql security definer set search_path = public as $$
declare k public.rental_blocks;
begin
  select b.* into k from public.rental_blocks b join public.rental_vehicles v on v.id = b.vehicle_id
   where b.id = p_block and v.owner_id = auth.uid() for update of b;
  if not found or k.end_date < public.rental_today() then raise exception 'Période introuvable ou déjà passée'; end if;
  if k.start_date >= public.rental_today() then delete from public.rental_blocks where id = p_block;
  else update public.rental_blocks set end_date = public.rental_today() - 1 where id = p_block; end if;
end;
$$;

-- Argent : compté le jour de la clôture, comme sur le relevé. Occupation : jours loués parmi les jours où le véhicule était publié et non bloqué.
create or replace function public.rental_dashboard(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_today date := public.rental_today(); v_last date; v_len int; v_out jsonb;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 or p_from < date '2020-01-01' or p_to > v_today + 366 then raise exception 'Période invalide : un an au maximum'; end if;
  v_last := least(p_to, v_today); v_len := p_to - p_from + 1;
  with paid as (
    select b.vehicle_id, (b.updated_at at time zone 'Africa/Abidjan')::date as day, b.status, b.owner_net_fcfa as net, b.deposit_kept_fcfa as kept, b.commission_fcfa as fee
    from public.rental_bookings b where b.owner_id = v_uid and b.status in ('terminee', 'annulee') and b.owner_net_fcfa + b.deposit_kept_fcfa > 0
  ), cars as (
    select v.id, v.model, v.plate, v.status::text as status, v.available, (v.created_at at time zone 'Africa/Abidjan')::date as since from public.rental_vehicles v where v.owner_id = v_uid
  ), taken as (   -- un jour loué compte une seule fois, même si deux locations se touchent
    select distinct b.vehicle_id, d::date as day from public.rental_bookings b
    cross join lateral generate_series(greatest(b.start_date, p_from), least(case when b.status in ('en_cours', 'litige') then greatest(b.end_date, v_today) else b.end_date end, v_last), interval '1 day') d
    where b.owner_id = v_uid and b.status in ('en_cours', 'litige', 'terminee')
  ), closed as (
    select distinct k.vehicle_id, d::date as day from public.rental_blocks k join cars c on c.id = k.vehicle_id
    cross join lateral generate_series(greatest(k.start_date, p_from), least(k.end_date, v_last), interval '1 day') d
    where not exists (select 1 from taken t where t.vehicle_id = k.vehicle_id and t.day = d::date)
  ), per_car as (
    select c.*, (select count(*) from taken t where t.vehicle_id = c.id)::int as days_rented,
      greatest(v_last - greatest(p_from, c.since) + 1 - (select count(*) from closed k where k.vehicle_id = c.id and k.day >= c.since), 0)::int as days_open,
      coalesce((select sum(net) from paid p where p.vehicle_id = c.id and p.day between p_from and p_to), 0)::bigint as net,
      coalesce((select sum(kept) from paid p where p.vehicle_id = c.id and p.day between p_from and p_to), 0)::bigint as kept,
      (select count(*) from public.rental_bookings b where b.vehicle_id = c.id and b.status = 'terminee' and (b.updated_at at time zone 'Africa/Abidjan')::date between p_from and p_to)::int as trips,
      (select round(avg(b.owner_stars), 1) from public.rental_bookings b where b.vehicle_id = c.id) as stars,
      (select count(b.owner_stars) from public.rental_bookings b where b.vehicle_id = c.id)::int as ratings
    from cars c
  ), asked as (
    select b.status from public.rental_bookings b where b.owner_id = v_uid and (b.created_at at time zone 'Africa/Abidjan')::date between p_from and p_to
  )
  select jsonb_build_object(
    'net', coalesce((select sum(net) from paid where day between p_from and p_to), 0), 'kept', coalesce((select sum(kept) from paid where day between p_from and p_to), 0),
    'commission', coalesce((select sum(fee) from paid where day between p_from and p_to), 0),
    'before', coalesce((select sum(net + kept) from paid where day between p_from - v_len and p_from - 1), 0),
    'coming', coalesce((select sum(rental_fcfa - round(rental_fcfa * 0.10)) from public.rental_bookings where owner_id = v_uid and status in ('acceptee', 'en_cours')), 0),
    'asked', (select count(*) from asked), 'accepted', (select count(*) from asked where status in ('acceptee', 'en_cours', 'litige', 'terminee')),
    'refused', (select count(*) from asked where status = 'refusee'), 'expired', (select count(*) from asked where status = 'expiree'),
    'months', (select jsonb_agg(jsonb_build_object('month', to_char(m, 'YYYY-MM'), 'value', coalesce((select sum(net + kept) from paid where day >= m::date and day < (m + interval '1 month')::date), 0)) order by m)
       from generate_series(date_trunc('month', v_today::timestamp) - interval '11 months', date_trunc('month', v_today::timestamp), interval '1 month') m),
    'cars', coalesce((select jsonb_agg(to_jsonb(p) order by p.net + p.kept desc, p.model, p.plate) from per_car p where p.status <> 'retiree' or p.days_rented > 0 or p.net + p.kept > 0), '[]'),
    'calendar', coalesce((select jsonb_agg(to_jsonb(x) order by x.start_date) from (
       select b.vehicle_id, b.start_date, case when b.status in ('en_cours', 'litige') then greatest(b.end_date, v_today) else b.end_date end as end_date, b.status::text as state, b.ref as label, null::uuid as block
       from public.rental_bookings b where b.owner_id = v_uid and b.status in ('demandee', 'acceptee', 'en_cours', 'litige')
       union all
       select k.vehicle_id, k.start_date, k.end_date, 'bloque', k.note, k.id from public.rental_blocks k join cars c on c.id = k.vehicle_id where k.end_date >= v_today and c.status <> 'retiree') x), '[]')
  ) into v_out;
  return v_out;
end;
$$;

-- Le bilan d'une année pour le locataire : ce qu'il a vraiment payé, remboursements déduits.
create or replace function public.rental_my_year(p_year int) returns table (trips int, days int, spent_fcfa bigint, kept_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select count(*) filter (where status = 'terminee')::int, coalesce(sum(end_date - start_date + 1) filter (where status = 'terminee'), 0)::int,
    coalesce(sum(rental_fcfa - rental_refund_fcfa), 0)::bigint, coalesce(sum(deposit_kept_fcfa), 0)::bigint
  from public.rental_bookings where renter_id = auth.uid() and status in ('terminee', 'annulee') and extract(year from updated_at at time zone 'Africa/Abidjan') = p_year
$$;

alter table public.rental_blocks enable row level security;
revoke all on public.rental_blocks from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('rental_block_add', 'rental_block_remove', 'rental_dashboard', 'rental_my_year') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
