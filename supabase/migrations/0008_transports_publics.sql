-- Lot 8 — Transports publics : lignes, prochains passages, itinéraires, alertes, titres et contrôle à bord.
-- AUCUNE ligne n'est livrée d'office : seules les lignes saisies par un opérateur (rôle actif) et validées par
-- Transvia sont publiées, étiquetées « officielle » ou « communautaire » par l'équipe.
-- Les horaires sont théoriques (première, dernière, fréquence) : pas de position en temps réel.
-- Hypothèses à valider : commission 5 % ; ticket valable 30 jours sur sa ligne, rendu tant qu'il n'est pas utilisé ;
-- pass valable sur toutes les lignes du même opérateur, remboursable avant son premier jour.

create type tp_mode as enum ('bus', 'bateau', 'minibus', 'metro', 'tramway');
create type tp_line_status as enum ('en_validation', 'publiee', 'refusee');
create type tp_pass_kind as enum ('ticket', 'jour', 'semaine', 'mois');
create type tp_pass_status as enum ('valide', 'utilise', 'rembourse', 'expire');

create table public.tp_operators (
  profile_id uuid primary key references public.profiles(id),
  name text not null check (length(trim(name)) >= 2),
  day_fcfa int check (day_fcfa between 100 and 200000),       -- null = pass non proposé
  week_fcfa int check (week_fcfa between 100 and 200000),
  month_fcfa int check (month_fcfa between 100 and 200000)
);

create table public.tp_controllers (
  operator_id uuid not null references public.tp_operators(profile_id),
  profile_id uuid not null references public.profiles(id),
  full_name text not null,
  created_at timestamptz not null default now(),
  primary key (operator_id, profile_id)
);
create index tp_controllers_profile_idx on public.tp_controllers (profile_id);

create table public.tp_lines (
  id uuid primary key default gen_random_uuid(),
  operator_id uuid not null references public.tp_operators(profile_id),
  code text not null check (length(trim(code)) between 1 and 12),
  mode tp_mode not null,
  official boolean not null default false,                    -- posé uniquement par l'équipe Transvia
  first_time time not null,
  last_time time not null,
  frequency_min int not null check (frequency_min between 2 and 180),
  weekend boolean not null default true,
  fare_fcfa int not null check (fare_fcfa between 50 and 20000),
  status tp_line_status not null default 'en_validation',
  reason text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (operator_id, code),
  check (last_time >= first_time)
);

create table public.tp_stops (
  line_id uuid not null references public.tp_lines(id) on delete cascade,
  seq int not null,
  name text not null check (length(trim(name)) >= 2),
  zone text not null references public.vtc_zones(name),
  offset_min int not null check (offset_min between 0 and 300), -- minutes depuis le premier arrêt
  primary key (line_id, seq)
);
create index tp_stops_zone_idx on public.tp_stops (zone);

create table public.tp_alerts (
  id uuid primary key default gen_random_uuid(),
  line_id uuid not null references public.tp_lines(id) on delete cascade,
  disruption boolean not null,                                -- vrai : perturbation ; faux : information
  message text not null check (length(trim(message)) between 5 and 300),
  created_at timestamptz not null default now(),
  lifted_at timestamptz
);
create index tp_alerts_line_idx on public.tp_alerts (line_id) where lifted_at is null;

create table public.tp_favorites (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  line_id uuid not null references public.tp_lines(id) on delete cascade,
  primary key (profile_id, line_id)
);
create index tp_favorites_line_idx on public.tp_favorites (line_id);

create table public.tp_passes (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,                                  -- 8 chiffres, lisible par le seul titulaire
  holder_id uuid not null references public.profiles(id),
  operator_id uuid not null references public.tp_operators(profile_id),
  line_id uuid references public.tp_lines(id),                -- ticket uniquement
  kind tp_pass_kind not null,
  price_fcfa int not null check (price_fcfa > 0),
  valid_from date not null,
  valid_until date not null,
  status tp_pass_status not null default 'valide',
  settled boolean not null default false,                     -- versé à l'opérateur
  net_fcfa int not null default 0,
  commission_fcfa int not null default 0,
  created_at timestamptz not null default now(),
  check ((kind = 'ticket') = (line_id is not null)),
  check (valid_until >= valid_from)
);
create index tp_passes_holder_idx on public.tp_passes (holder_id, created_at desc);
create index tp_passes_operator_idx on public.tp_passes (operator_id, created_at desc);
create index tp_passes_open_idx on public.tp_passes (valid_until) where status = 'valide';

create table public.tp_checks (
  id bigint generated always as identity primary key,
  pass_id uuid not null references public.tp_passes(id),
  line_id uuid not null references public.tp_lines(id),
  checked_by uuid not null references public.profiles(id),
  at timestamptz not null default now()
);
create index tp_checks_pass_idx on public.tp_checks (pass_id, at desc);

-- ---------- Internes ----------
create or replace function public.tp_today() returns date
language sql stable set search_path = public as $$ select (now() at time zone 'Africa/Abidjan')::date $$;

create or replace function public.tp_operator_ok(p_operator uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id
                 where r.profile_id = p_operator and r.role = 'operateur_tp' and r.status = 'actif' and p.status = 'actif')
$$;

-- Ligne visible du public : publiée, en service, opérateur non suspendu. Appelée par les règles d'accès.
create or replace function public.tp_visible(p_line uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.tp_lines l where l.id = p_line and l.status = 'publiee' and l.active and public.tp_operator_ok(l.operator_id))
$$;

create or replace function public.tp_require_operator() returns uuid
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not public.tp_operator_ok(auth.uid()) then raise exception 'Rôle Opérateur de transport public non activé : demandez-le depuis Mon compte'; end if;
  return auth.uid();
end;
$$;

-- Prochains passages théoriques : heure de départ du terminus + trajet jusqu'à l'arrêt.
create or replace function public.tp_next_times(p_line uuid, p_offset int, p_count int) returns timestamptz[]
language sql stable security definer set search_path = public as $$
  select array_agg(t order by t) from (
    select ((d + g) + make_interval(mins => p_offset)) at time zone 'Africa/Abidjan' as t
    from public.tp_lines l
    cross join lateral (select (public.tp_today() + n)::timestamp as d from generate_series(-1, 3) n) days
    cross join lateral (select make_interval(mins => m) as g from generate_series(
        (extract(epoch from l.first_time) / 60)::int, (extract(epoch from l.last_time) / 60)::int, l.frequency_min) m) dep
    where l.id = p_line and (l.weekend or extract(isodow from d) < 6)
      and ((d + g) + make_interval(mins => p_offset)) at time zone 'Africa/Abidjan' >= date_trunc('minute', now())
    order by t limit p_count) x
$$;

create or replace function public.tp_pay_operator(p_pass uuid) returns void
language plpgsql security definer set search_path = public as $$
declare p public.tp_passes; v_comm int;
begin
  select * into p from public.tp_passes where id = p_pass for update;
  if p.settled or p.status = 'rembourse' then return; end if;
  v_comm := round(p.price_fcfa * 0.05);
  perform public.wallet_post(p.operator_id, p.price_fcfa - v_comm, 'revenu', 'Titre de transport (' || p.kind || ')', auth.uid());
  update public.tp_passes set settled = true, commission_fcfa = v_comm, net_fcfa = p.price_fcfa - v_comm where id = p_pass;
end;
$$;

-- Échéances : ticket jamais utilisé → rendu ; pass entamé → versé à l'opérateur ; pass fini → expiré.
create or replace function public.tp_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  for r in select id, kind, holder_id, price_fcfa, settled, valid_until from public.tp_passes
    where status = 'valide' and (valid_until < public.tp_today() or (kind <> 'ticket' and not settled and valid_from <= public.tp_today()))
    order by id for update skip locked loop
    if r.kind = 'ticket' then
      perform public.wallet_post(r.holder_id, r.price_fcfa, 'remboursement', 'Ticket non utilisé', auth.uid());
      update public.tp_passes set status = 'rembourse' where id = r.id;
    else
      perform public.tp_pay_operator(r.id);
      if r.valid_until < public.tp_today() then update public.tp_passes set status = 'expire' where id = r.id; end if;
    end if;
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- ---------- Information voyageur (publique, sans compte) ----------
create or replace function public.tp_passages(p_zone text)
returns table (line_id uuid, code text, mode tp_mode, official boolean, operator text, stop_name text, toward text,
               frequency_min int, fare_fcfa int, next_at timestamptz[])
language sql stable security definer set search_path = public as $$
  with lines as (
    select l.*, o.name as op, (select max(offset_min) from public.tp_stops s where s.line_id = l.id) as total
    from public.tp_lines l join public.tp_operators o on o.profile_id = l.operator_id where public.tp_visible(l.id))
  select * from (
  select l.id, l.code, l.mode, l.official, l.op, s.name as stop, e.name as terminus, l.frequency_min, l.fare_fcfa,
         public.tp_next_times(l.id, case when dir.back then l.total - s.offset_min else s.offset_min end, 3) as nx
  from lines l
  join public.tp_stops s on s.line_id = l.id and s.zone = p_zone
  cross join (values (false), (true)) dir(back)
  join public.tp_stops e on e.line_id = l.id and e.offset_min = case when dir.back then 0 else l.total end
  where s.seq <> e.seq) x
  order by x.nx[1], x.code
$$;

-- Itinéraire : ligne directe ou une correspondance dans un même quartier. Durée = trajet + attente moyenne
-- (demi-fréquence) + 5 min de marche à la correspondance.
create or replace function public.tp_plan(p_from text, p_to text)
returns table (minutes int, fare_fcfa int, line1 uuid, code1 text, board1 text, alight1 text, toward1 text, next1 timestamptz,
               line2 uuid, code2 text, board2 text, alight2 text, toward2 text, transfer_zone text)
language sql stable security definer set search_path = public as $$
  with leg as (
    select l.id, l.code, l.fare_fcfa, l.frequency_min, a.zone as za, b.zone as zb, a.name as na, b.name as nb,
           abs(b.offset_min - a.offset_min) as ride,
           case when b.seq > a.seq then a.offset_min else mx.total - a.offset_min end as off,
           (select t.name from public.tp_stops t where t.line_id = l.id and t.offset_min = case when b.seq > a.seq then mx.total else 0 end) as toward
    from public.tp_lines l
    join lateral (select max(offset_min) total from public.tp_stops where line_id = l.id) mx on true
    join public.tp_stops a on a.line_id = l.id
    join public.tp_stops b on b.line_id = l.id and b.seq <> a.seq and b.zone <> a.zone
    where public.tp_visible(l.id)),
  options as (
    select distinct on (x.id) x.ride + x.frequency_min / 2 as mins, x.fare_fcfa as fare, x.id i1, x.code c1, x.na b1, x.nb a1, x.toward t1, x.off,
           null::uuid i2, null::text c2, null::text b2, null::text a2, null::text t2, null::text tz
    from leg x where x.za = p_from and x.zb = p_to order by x.id, x.ride),
  transfers as (
    select distinct on (x.id, y.id) x.ride + x.frequency_min / 2 + 5 + y.frequency_min / 2 + y.ride as mins, x.fare_fcfa + y.fare_fcfa as fare,
           x.id i1, x.code c1, x.na b1, x.nb a1, x.toward t1, x.off, y.id i2, y.code c2, y.na b2, y.nb a2, y.toward t2, x.zb tz
    from leg x join leg y on y.za = x.zb and y.id <> x.id
    where x.za = p_from and y.zb = p_to and x.zb <> p_to and y.za <> p_from
    order by x.id, y.id, x.ride + y.ride),
  best as (select * from options union all select * from transfers order by mins, fare limit 3)
  select mins, fare, i1, c1, b1, a1, t1, (public.tp_next_times(i1, off, 1))[1], i2, c2, b2, a2, t2, tz from best where p_from <> p_to order by mins, fare
$$;

-- ---------- Voyageur connecté ----------
create or replace function public.tp_toggle_favorite(p_line uuid) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  delete from public.tp_favorites where profile_id = auth.uid() and line_id = p_line;
  if found then return false; end if;
  if not public.tp_visible(p_line) then raise exception 'Ligne introuvable'; end if;
  insert into public.tp_favorites values (auth.uid(), p_line);
  return true;
end;
$$;

-- p_target : ligne pour un ticket, opérateur pour un pass. p_expected : prix affiché ; s'il a changé, rien n'est débité.
create or replace function public.tp_buy(p_kind tp_pass_kind, p_target uuid, p_start date, p_expected int) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_op uuid; v_line uuid; v_price int; v_from date; v_until date; v_bal bigint; v_code text; v_id uuid;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if p_kind = 'ticket' then
    if not public.tp_visible(p_target) then raise exception 'Ligne indisponible'; end if;
    select id, operator_id, fare_fcfa into v_line, v_op, v_price from public.tp_lines where id = p_target;
    v_from := public.tp_today(); v_until := v_from + 30;
  else
    v_op := p_target;
    if not exists (select 1 from public.tp_lines where operator_id = v_op and public.tp_visible(id)) then raise exception 'Aucune ligne en service chez cet opérateur'; end if;
    select case p_kind when 'jour' then day_fcfa when 'semaine' then week_fcfa else month_fcfa end into v_price from public.tp_operators where profile_id = v_op;
    if v_price is null then raise exception 'Ce pass n''est pas proposé par l''opérateur'; end if;
    v_from := coalesce(p_start, public.tp_today());
    if v_from < public.tp_today() or v_from > public.tp_today() + 30 then raise exception 'Premier jour : d''aujourd''hui à 30 jours'; end if;
    v_until := v_from + case p_kind when 'jour' then 0 when 'semaine' then 6 else 29 end;
  end if;
  if p_expected is distinct from v_price then raise exception 'Le tarif a changé : vérifiez le nouveau prix'; end if;
  select balance_fcfa into v_bal from public.wallets where profile_id = v_uid;
  if v_bal is null or v_bal < v_price then raise exception 'Solde Wallet insuffisant : il faut % FCFA', v_price; end if;
  loop
    v_code := lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 7))::bit(28)::int % 100000000)::text, 8, '0');
    exit when not exists (select 1 from public.tp_passes where code = v_code);
  end loop;
  perform public.wallet_post(v_uid, -v_price, 'paiement', 'Titre de transport (' || p_kind || ')', v_uid);
  insert into public.tp_passes (code, holder_id, operator_id, line_id, kind, price_fcfa, valid_from, valid_until)
  values (v_code, v_uid, v_op, v_line, p_kind, v_price, v_from, v_until) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.tp_refund(p_pass uuid) returns int
language plpgsql security definer set search_path = public as $$
declare p public.tp_passes;
begin
  select * into p from public.tp_passes where id = p_pass and holder_id = auth.uid() for update;
  if not found or p.status <> 'valide' then raise exception 'Titre introuvable ou déjà utilisé'; end if;
  if p.settled or (p.kind <> 'ticket' and p.valid_from <= public.tp_today()) then raise exception 'Ce pass a commencé : il n''est plus remboursable'; end if;
  perform public.wallet_post(p.holder_id, p.price_fcfa, 'remboursement', 'Titre de transport remboursé', auth.uid());
  update public.tp_passes set status = 'rembourse' where id = p_pass;
  return p.price_fcfa;
end;
$$;

create or replace function public.tp_my_codes() returns table (pass_id uuid, code text)
language sql stable security definer set search_path = public as $$
  select id, code from public.tp_passes where holder_id = auth.uid() and status = 'valide'
$$;

-- ---------- Opérateur ----------
create or replace function public.tp_save_operator(p_name text, p_day int, p_week int, p_month int) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.tp_require_operator();
begin
  if length(trim(coalesce(p_name, ''))) < 2 then raise exception 'Nom de l''opérateur obligatoire'; end if;
  if least(p_day, p_week, p_month) < 100 or greatest(p_day, p_week, p_month) > 200000 then raise exception 'Prix d''un pass de 100 à 200 000 FCFA'; end if;
  insert into public.tp_operators values (v_uid, trim(p_name), p_day, p_week, p_month)
  on conflict (profile_id) do update set name = excluded.name, day_fcfa = excluded.day_fcfa, week_fcfa = excluded.week_fcfa, month_fcfa = excluded.month_fcfa;
end;
$$;

create or replace function public.tp_check_schedule(p_first time, p_last time, p_freq int, p_fare int) returns void
language plpgsql immutable set search_path = public as $$
begin
  if p_first is null or p_last is null or p_last < p_first then raise exception 'Horaires invalides : le dernier départ doit suivre le premier, avant minuit'; end if;
  if p_freq is null or p_freq not between 2 and 180 then raise exception 'Fréquence de 2 à 180 minutes'; end if;
  if p_fare is null or p_fare not between 50 and 20000 then raise exception 'Tarif de 50 à 20 000 FCFA'; end if;
end;
$$;

-- p_stops : [{"name","zone","min"}, …] dans l'ordre. Une ligne refusée peut être corrigée avec le même numéro.
create or replace function public.tp_submit_line(p_code text, p_mode tp_mode, p_first time, p_last time, p_freq int, p_weekend boolean, p_fare int, p_stops jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.tp_require_operator(); v_id uuid; s record; v_prev int := -1; v_n int := 0;
begin
  if not exists (select 1 from public.tp_operators where profile_id = v_uid) then raise exception 'Renseignez d''abord le nom de votre réseau'; end if;
  if length(trim(coalesce(p_code, ''))) not between 1 and 12 then raise exception 'Numéro de ligne de 1 à 12 caractères'; end if;
  perform public.tp_check_schedule(p_first, p_last, p_freq, p_fare);
  if jsonb_typeof(p_stops) is distinct from 'array' or jsonb_array_length(p_stops) not between 2 and 40 then raise exception 'Une ligne a de 2 à 40 arrêts'; end if;
  insert into public.tp_lines as l (operator_id, code, mode, first_time, last_time, frequency_min, weekend, fare_fcfa)
  values (v_uid, upper(trim(p_code)), p_mode, p_first, p_last, p_freq, coalesce(p_weekend, true), p_fare)
  on conflict (operator_id, code) do update set mode = excluded.mode, first_time = excluded.first_time, last_time = excluded.last_time,
    frequency_min = excluded.frequency_min, weekend = excluded.weekend, fare_fcfa = excluded.fare_fcfa, status = 'en_validation', reason = null
    where l.status = 'refusee'
  returning l.id into v_id;
  if v_id is null then raise exception 'Vous avez déjà une ligne avec ce numéro'; end if;
  delete from public.tp_stops where line_id = v_id;
  for s in select ord, e->>'name' as name, e->>'zone' as zone, (e->>'min')::int as m from jsonb_array_elements(p_stops) with ordinality t(e, ord) order by ord loop
    if length(trim(coalesce(s.name, ''))) < 2 then raise exception 'Arrêt % : nom obligatoire', s.ord; end if;
    if not exists (select 1 from public.vtc_zones where name = s.zone) then raise exception 'Arrêt % : quartier inconnu', s.ord; end if;
    if s.m is null or s.m <= v_prev or s.m > 300 or (s.ord = 1 and s.m <> 0) then
      raise exception 'Arrêt % : les minutes partent de 0 et augmentent à chaque arrêt', s.ord;
    end if;
    insert into public.tp_stops values (v_id, s.ord, trim(s.name), s.zone, s.m);
    v_prev := s.m; v_n := v_n + 1;
  end loop;
  return v_id;
end;
$$;

create or replace function public.tp_update_line(p_line uuid, p_first time, p_last time, p_freq int, p_weekend boolean, p_fare int, p_active boolean) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.tp_require_operator();
begin
  perform public.tp_check_schedule(p_first, p_last, p_freq, p_fare);
  update public.tp_lines set first_time = p_first, last_time = p_last, frequency_min = p_freq, weekend = coalesce(p_weekend, false),
         fare_fcfa = p_fare, active = coalesce(p_active, false) where id = p_line and operator_id = v_uid;
  if not found then raise exception 'Ligne introuvable'; end if;
end;
$$;

create or replace function public.tp_publish_alert(p_line uuid, p_disruption boolean, p_message text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.tp_require_operator(); v_id uuid;
begin
  if length(trim(coalesce(p_message, ''))) not between 5 and 300 then raise exception 'Message de 5 à 300 caractères'; end if;
  if not exists (select 1 from public.tp_lines where id = p_line and operator_id = v_uid and status = 'publiee') then raise exception 'Ligne introuvable ou non publiée'; end if;
  insert into public.tp_alerts (line_id, disruption, message) values (p_line, coalesce(p_disruption, true), trim(p_message)) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.tp_lift_alert(p_alert uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.tp_alerts a set lifted_at = now() from public.tp_lines l
   where a.id = p_alert and l.id = a.line_id and l.operator_id = auth.uid() and a.lifted_at is null;
  if not found then raise exception 'Alerte introuvable ou déjà levée'; end if;
end;
$$;

create or replace function public.tp_add_controller(p_email text) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.tp_require_operator(); v_who uuid; v_name text;
begin
  if not exists (select 1 from public.tp_operators where profile_id = v_uid) then raise exception 'Renseignez d''abord le nom de votre réseau'; end if;
  select u.id, p.full_name into v_who, v_name from auth.users u join public.profiles p on p.id = u.id where lower(u.email) = lower(trim(p_email));
  if v_who is null then raise exception 'Aucun compte Transvia avec cet e-mail : le contrôleur doit d''abord s''inscrire'; end if;
  insert into public.tp_controllers (operator_id, profile_id, full_name) values (v_uid, v_who, v_name) on conflict do nothing;
end;
$$;

create or replace function public.tp_remove_controller(p_profile uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from public.tp_controllers where operator_id = auth.uid() and profile_id = p_profile;
  if not found then raise exception 'Contrôleur introuvable'; end if;
end;
$$;

-- ---------- Contrôle à bord (opérateur ou contrôleur) ----------
create or replace function public.tp_control_lines() returns table (id uuid, code text, operator text)
language sql stable security definer set search_path = public as $$
  select l.id, l.code, o.name from public.tp_lines l join public.tp_operators o on o.profile_id = l.operator_id
  where l.status = 'publiee' and (l.operator_id = auth.uid()
    or exists (select 1 from public.tp_controllers c where c.operator_id = l.operator_id and c.profile_id = auth.uid()))
  order by o.name, l.code
$$;

create or replace function public.tp_validate(p_code text, p_line uuid)
returns table (kind tp_pass_kind, holder text, valid_until date, previous_check timestamptz)
language plpgsql security definer set search_path = public as $$
declare p public.tp_passes; v_op uuid; v_prev timestamptz;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select l.operator_id into v_op from public.tp_lines l where l.id = p_line and l.status = 'publiee' and (l.operator_id = auth.uid()
    or exists (select 1 from public.tp_controllers c where c.operator_id = l.operator_id and c.profile_id = auth.uid()));
  if v_op is null then raise exception 'Vous ne contrôlez pas cette ligne'; end if;
  select * into p from public.tp_passes t where t.code = regexp_replace(coalesce(p_code, ''), '\s', '', 'g') and t.operator_id = v_op for update;
  if not found then raise exception 'Titre inconnu sur ce réseau'; end if;
  if p.status = 'utilise' then raise exception 'Ticket déjà utilisé'; end if;
  if p.status = 'rembourse' then raise exception 'Titre remboursé : non valable'; end if;
  if p.status = 'expire' or p.valid_until < public.tp_today() then raise exception 'Titre expiré le %', to_char(p.valid_until, 'DD/MM/YYYY'); end if;
  if p.valid_from > public.tp_today() then raise exception 'Pass valable à partir du %', to_char(p.valid_from, 'DD/MM/YYYY'); end if;
  if p.kind = 'ticket' and p.line_id <> p_line then raise exception 'Ticket valable sur une autre ligne'; end if;
  select max(c.at) into v_prev from public.tp_checks c where c.pass_id = p.id;
  insert into public.tp_checks (pass_id, line_id, checked_by) values (p.id, p_line, auth.uid());
  perform public.tp_pay_operator(p.id);
  if p.kind = 'ticket' then update public.tp_passes set status = 'utilise' where id = p.id; end if;
  return query select p.kind, pr.full_name, p.valid_until, v_prev from public.profiles pr where pr.id = p.holder_id;
end;
$$;

-- ---------- Équipe Transvia ----------
create or replace function public.tp_decide_line(p_line uuid, p_accept boolean, p_official boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_op uuid;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_accept is null then raise exception 'Décision invalide'; end if;
  if not p_accept and coalesce(trim(p_reason), '') = '' then raise exception 'Motif obligatoire pour un refus'; end if;
  update public.tp_lines set status = case when p_accept then 'publiee' else 'refusee' end::tp_line_status,
         official = p_accept and coalesce(p_official, false), reason = case when p_accept then null else trim(p_reason) end
   where id = p_line returning operator_id into v_op;
  if not found then raise exception 'Ligne introuvable'; end if;
  perform public.log_admin('transport ligne ' || case when p_accept then 'publiée' else 'refusée' end, v_op, coalesce(p_reason, p_line::text));
end;
$$;

-- ---------- Droits : uniquement les fonctions de ce lot ----------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'tp\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('tp_passages', 'tp_plan', 'tp_visible') then
      execute format('grant execute on function %s to anon, authenticated', f.sig);
    elsif f.proname not in ('tp_today', 'tp_operator_ok', 'tp_require_operator', 'tp_next_times', 'tp_pay_operator', 'tp_check_schedule') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;

alter table public.tp_operators enable row level security;
alter table public.tp_controllers enable row level security;
alter table public.tp_lines enable row level security;
alter table public.tp_stops enable row level security;
alter table public.tp_alerts enable row level security;
alter table public.tp_favorites enable row level security;
alter table public.tp_passes enable row level security;
alter table public.tp_checks enable row level security;

create policy tp_operators_read on public.tp_operators for select to anon, authenticated using (true);
create policy tp_lines_anon on public.tp_lines for select to anon using (public.tp_visible(id));
create policy tp_lines_auth on public.tp_lines for select to authenticated
  using (operator_id = (select auth.uid()) or (select public.is_staff()) or public.tp_visible(id)
         or exists (select 1 from public.tp_passes p where p.line_id = tp_lines.id and p.holder_id = (select auth.uid())));
create policy tp_stops_read on public.tp_stops for select to anon, authenticated using (exists (select 1 from public.tp_lines l where l.id = line_id));
create policy tp_alerts_read on public.tp_alerts for select to anon, authenticated
  using (lifted_at is null and exists (select 1 from public.tp_lines l where l.id = line_id));
create policy tp_favorites_own on public.tp_favorites for select to authenticated using (profile_id = (select auth.uid()));
create policy tp_passes_read on public.tp_passes for select to authenticated
  using (holder_id = (select auth.uid()) or operator_id = (select auth.uid()) or (select public.is_staff()));
create policy tp_controllers_read on public.tp_controllers for select to authenticated
  using (operator_id = (select auth.uid()) or profile_id = (select auth.uid()) or (select public.is_staff()));
create policy tp_checks_read on public.tp_checks for select to authenticated
  using (checked_by = (select auth.uid()) or (select public.is_staff()) or exists (select 1 from public.tp_passes p where p.id = pass_id));

revoke all on public.tp_operators, public.tp_controllers, public.tp_lines, public.tp_stops, public.tp_alerts, public.tp_favorites,
  public.tp_passes, public.tp_checks from anon, authenticated;
grant select on public.tp_operators, public.tp_lines, public.tp_stops, public.tp_alerts to anon, authenticated;
grant select on public.tp_controllers, public.tp_favorites, public.tp_checks to authenticated;
-- tout sauf le code du titre
grant select (id, holder_id, operator_id, line_id, kind, price_fcfa, valid_from, valid_until, status, settled, net_fcfa, commission_fcfa, created_at)
  on public.tp_passes to authenticated;
