-- Lot 30 (2/2) — Vente au guichet en espèces, étiquettes de bagages, file d'attente en gare, facture d'entreprise en fin de mois.
-- Hypothèses à valider : au guichet, la compagnie garde les espèces et Transvia prélève ses 8 % sur le Wallet de la compagnie, au moment
-- de la vente ; un bagage en soute compris par voyageur, 2 000 FCFA le bagage en plus ; une facture se paie sous 15 jours ; le Fret
-- reste payé par le Wallet ; seule la Finance ou le Fondateur accorde un plafond de facturation.

-- ========================= GUICHET =========================
alter table public.bus_bookings alter column passenger_id drop not null, drop constraint bus_bookings_total_fcfa_check,
  add column channel text not null default 'en_ligne' check (channel in ('en_ligne', 'guichet')),
  add column cash_fcfa int not null default 0 check (cash_fcfa >= 0),              -- reçu en espèces par la compagnie, hors Wallet
  add column desk_fee_fcfa int not null default 0 check (desk_fee_fcfa >= 0),      -- commission déjà prélevée sur ces espèces
  add column desk_by uuid references public.profiles(id),
  add constraint bus_bookings_total_fcfa_check check (total_fcfa > 0 or (channel = 'guichet' and total_fcfa = 0 and passenger_id is null)),
  add constraint bus_bookings_passenger_check check (passenger_id is not null or channel = 'guichet');
create index bus_bookings_desk_idx on public.bus_bookings (created_at) where channel = 'guichet';

-- Compagnie du départ si je fais partie de son équipe (propriétaire, gestionnaire ou agent de gare).
create or replace function public.bus_desk_company(p_departure uuid) returns uuid
language sql stable security definer set search_path = public as $$ select d.company_id from public.bus_departures d where d.id = p_departure and d.company_id = public.colis_station() $$;
-- Commission sur des espèces : prise sur le Wallet de la compagnie.
create or replace function public.bus_desk_fee(p_company uuid, p_cash int, p_label text) returns int
language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v int := round(p_cash * 0.08);
begin
  select owner_id into v_owner from public.bus_companies where id = p_company;
  if coalesce((select balance_fcfa from public.wallets where profile_id = v_owner for update), 0) < v then raise exception 'Wallet de la compagnie insuffisant pour la commission (% FCFA) : son propriétaire doit le recharger', v; end if;
  if v > 0 then perform public.wallet_post(v_owner, -v, 'commission', p_label, auth.uid()); end if;
  return v;
end;
$$;
create or replace function public.bus_desk_sell(p_departure uuid, p_seats jsonb, p_baggage_extra int default 0) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_company uuid := public.bus_desk_company(p_departure); d public.bus_departures; v_cap int; s jsonb; v_n int; v_seat int; v_total int; v_id uuid; v_ref text; v_windows int := 0;
begin
  if v_company is null then raise exception 'Réservé à l''équipe de la compagnie'; end if;
  select * into d from public.bus_departures where id = p_departure for update;     -- verrou : pas de sur-réservation
  if d.status <> 'programme' or d.departs_at + make_interval(mins => d.delay_min) <= now() then raise exception 'Départ indisponible'; end if;
  if jsonb_typeof(p_seats) is distinct from 'array' then raise exception 'Sièges invalides'; end if;
  v_n := jsonb_array_length(p_seats);
  if v_n not between 1 and 10 then raise exception 'De 1 à 10 sièges par vente'; end if;
  if p_baggage_extra is null or p_baggage_extra not between 0 and 4 then raise exception 'Bagages supplémentaires : 0 à 4'; end if;
  select seats into v_cap from public.bus_vehicles where id = d.vehicle_id;
  for s in select * from jsonb_array_elements(p_seats) loop
    v_seat := (s->>'seat')::int;
    if v_seat is null or v_seat < 1 or v_seat > v_cap then raise exception 'Siège % invalide', v_seat; end if;
    if length(trim(coalesce(s->>'name', ''))) not between 2 and 80 then raise exception 'Nom du voyageur obligatoire pour le siège %', v_seat; end if;
    if exists (select 1 from public.bus_booking_seats where departure_id = p_departure and seat_no = v_seat and active) then raise exception 'Le siège % vient d''être réservé', v_seat; end if;
    if ((v_seat - 1) % 4) + 1 in (1, 4) then v_windows := v_windows + 1; end if;
  end loop;
  if (select count(distinct (e->>'seat')::int) from jsonb_array_elements(p_seats) e) <> v_n then raise exception 'Siège en double'; end if;
  v_total := d.price_fcfa * v_n + 500 * v_windows + 2000 * p_baggage_extra;
  v_ref := 'TVB-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
  insert into public.bus_bookings (ref, departure_id, passenger_id, baggage_extra, total_fcfa, channel, cash_fcfa, desk_fee_fcfa, desk_by)
  values (v_ref, p_departure, null, p_baggage_extra, 0, 'guichet', v_total, public.bus_desk_fee(v_company, v_total, 'Commission guichet ' || v_ref), auth.uid()) returning id into v_id;
  insert into public.bus_booking_seats (booking_id, departure_id, seat_no, passenger_name, passenger_phone)
  select v_id, p_departure, (e->>'seat')::int, trim(e->>'name'), nullif(left(trim(coalesce(e->>'phone', '')), 20), '') from jsonb_array_elements(p_seats) e;
  return v_id;
end;
$$;
-- Annulation au guichet : les espèces sont rendues par l'agent, Transvia rend toute sa commission.
create or replace function public.bus_desk_cancel(p_booking uuid) returns int
language plpgsql security definer set search_path = public as $$
declare b public.bus_bookings; d public.bus_departures;
begin
  select * into b from public.bus_bookings where id = p_booking for update; select * into d from public.bus_departures where id = b.departure_id;
  if b.id is null or public.bus_desk_company(b.departure_id) is null then raise exception 'Billet introuvable'; end if;
  if b.channel <> 'guichet' then raise exception 'Ce billet a été payé en ligne : son voyageur l''annule depuis son compte'; end if;
  if b.status <> 'confirme' or d.status <> 'programme' then raise exception 'Ce billet ne peut plus être annulé'; end if;
  perform public.bus_settle(p_booking, 0, 'annule', true);
  return b.cash_fcfa;
end;
$$;
create or replace function public.bus_desk_find(p_ref text) returns uuid
language sql stable security definer set search_path = public as $$
  select b.id from public.bus_bookings b where b.ref = upper(trim(p_ref)) and public.bus_desk_company(b.departure_id) is not null
  union select s.booking_id from public.bus_booking_seats s where s.code = upper(trim(p_ref)) and public.bus_desk_company(s.departure_id) is not null limit 1 $$;
-- ========================= BAGAGES =========================
create table public.bus_bags (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references public.bus_bookings(id),
  departure_id uuid not null references public.bus_departures(id),
  code text not null unique default 'TVG-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)),
  cash boolean not null default false,                 -- bagage en plus payé en espèces en gare
  tagged_by uuid not null references public.profiles(id), tagged_at timestamptz not null default now(),
  loaded_at timestamptz, returned_at timestamptz, returned_by uuid references public.profiles(id)
);
create index bus_bags_booking_idx on public.bus_bags (booking_id);
create index bus_bags_departure_idx on public.bus_bags (departure_id);
create or replace function public.bus_bag_add(p_booking uuid, p_count int, p_cash boolean default false) returns int
language plpgsql security definer set search_path = public as $$
declare b public.bus_bookings; v_company uuid; v_free int; v_more int; v_fee int := 0;
begin
  select * into b from public.bus_bookings where id = p_booking for update; v_company := public.bus_desk_company(b.departure_id);
  if b.id is null or v_company is null then raise exception 'Billet introuvable'; end if;
  if b.status not in ('confirme', 'embarque') or (select status from public.bus_departures where id = b.departure_id) <> 'programme' then raise exception 'Trop tard pour enregistrer un bagage'; end if;
  if p_count is null or p_count not between 1 and 10 then raise exception 'De 1 à 10 bagages à la fois'; end if;
  v_free := (select count(*) from public.bus_booking_seats where booking_id = p_booking and active) + b.baggage_extra - (select count(*) from public.bus_bags where booking_id = p_booking);
  v_more := greatest(p_count - greatest(v_free, 0), 0);
  if v_more > 0 and p_cash is not true then raise exception '% bagage(s) en plus à payer : % FCFA en espèces', v_more, v_more * 2000; end if;
  if b.baggage_extra + v_more > 4 then raise exception 'Bagages supplémentaires : 0 à 4'; end if;
  if v_more > 0 then
    v_fee := public.bus_desk_fee(v_company, v_more * 2000, 'Commission bagage ' || b.ref);
    update public.bus_bookings set baggage_extra = baggage_extra + v_more, cash_fcfa = cash_fcfa + v_more * 2000, desk_fee_fcfa = desk_fee_fcfa + v_fee, updated_at = now() where id = p_booking;
  end if;
  insert into public.bus_bags (booking_id, departure_id, tagged_by, cash) select p_booking, b.departure_id, auth.uid(), n > p_count - v_more from generate_series(1, p_count) n;
  return v_more * 2000;
end;
$$;
create or replace function public.bus_bag_info(p_code text) returns table (code text, state text, ref text, names text, origin text, destination text, departs_at timestamptz, departure_status text, tagged_at timestamptz, loaded_at timestamptz, returned_at timestamptz)
language sql stable security definer set search_path = public as $$
  select g.code, case when g.returned_at is not null then 'rendu' when d.status = 'termine' then 'a_rendre' when g.loaded_at is not null then 'charge' else 'enregistre' end, b.ref, (select string_agg(s.passenger_name, ', ' order by s.seat_no) from public.bus_booking_seats s where s.booking_id = b.id and s.active),
    d.origin, d.destination, d.departs_at, d.status::text, g.tagged_at, g.loaded_at, g.returned_at
  from public.bus_bags g join public.bus_bookings b on b.id = g.booking_id join public.bus_departures d on d.id = g.departure_id where g.code = upper(trim(p_code)) and public.bus_can_run(g.departure_id) $$;
create or replace function public.bus_bag_load(p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare g public.bus_bags;
begin
  select * into g from public.bus_bags where code = upper(trim(p_code)) for update;
  if g.id is null or not public.bus_can_run(g.departure_id) then raise exception 'Bagage inconnu, ou d''un départ que vous ne contrôlez pas'; end if;
  if (select status from public.bus_departures where id = g.departure_id) <> 'programme' then raise exception 'Cet autocar est déjà parti'; end if;
  if (select status from public.bus_bookings where id = g.booking_id) not in ('confirme', 'embarque') then raise exception 'Billet refusé : annulé'; end if;
  if g.loaded_at is not null then raise exception 'Bagage déjà en soute'; end if;
  update public.bus_bags set loaded_at = now() where id = g.id;
  return g.code;
end;
$$;
-- Remise contre une preuve : la référence du billet ou le QR code d'un voyageur de ce billet.
create or replace function public.bus_bag_return(p_code text, p_proof text) returns text
language plpgsql security definer set search_path = public as $$
declare g public.bus_bags; v text := upper(trim(coalesce(p_proof, '')));
begin
  select * into g from public.bus_bags where code = upper(trim(p_code)) for update;
  if g.id is null or not public.bus_can_run(g.departure_id) then raise exception 'Bagage inconnu, ou d''un départ que vous ne contrôlez pas'; end if;
  if g.returned_at is not null then raise exception 'Bagage déjà rendu'; end if;
  if (select status from public.bus_departures where id = g.departure_id) = 'en_route' then raise exception 'L''autocar n''est pas encore arrivé'; end if;
  if not exists (select 1 from public.bus_bookings b where b.id = g.booking_id and b.ref = v) and not exists (select 1 from public.bus_booking_seats s where s.booking_id = g.booking_id and s.code = v) then raise exception 'Ce billet ne correspond pas à ce bagage'; end if;
  update public.bus_bags set returned_at = now(), returned_by = auth.uid() where id = g.id;
  return g.code;
end;
$$;
create or replace function public.bus_bag_list(p_departure uuid) returns table (code text, ref text, names text, seats text, tagged_at timestamptz, loaded_at timestamptz, returned_at timestamptz)
language sql stable security definer set search_path = public as $$
  select g.code, b.ref, (select string_agg(s.passenger_name, ', ' order by s.seat_no) from public.bus_booking_seats s where s.booking_id = b.id and s.active), (select string_agg(s.seat_no::text, ', ' order by s.seat_no) from public.bus_booking_seats s where s.booking_id = b.id and s.active), g.tagged_at, g.loaded_at, g.returned_at
  from public.bus_bags g join public.bus_bookings b on b.id = g.booking_id where g.departure_id = p_departure and public.bus_can_run(p_departure) order by g.returned_at is not null, g.tagged_at $$;
create or replace function public.bus_my_bags(p_booking uuid) returns table (code text, loaded boolean, returned boolean)
language sql stable security definer set search_path = public as $$ select g.code, g.loaded_at is not null, g.returned_at is not null from public.bus_bags g join public.bus_bookings b on b.id = g.booking_id where b.id = p_booking and b.passenger_id = auth.uid() order by g.tagged_at, g.code $$;
-- Fiche d'un billet pour la gare : billets à imprimer, bagages, argent reçu en espèces.
create or replace function public.bus_desk_ticket(p_booking uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', b.id, 'ref', b.ref, 'channel', b.channel, 'status', b.status, 'cash', b.cash_fcfa, 'extra', b.baggage_extra, 'sold_at', b.created_at, 'agent', (select full_name from public.profiles where id = b.desk_by), 'company', c.name, 'phone', c.phone,
    'origin', d.origin, 'destination', d.destination, 'departs_at', d.departs_at, 'arrives_at', d.arrives_at, 'delay', d.delay_min, 'quay', d.quay, 'departure', d.id, 'departure_status', d.status, 'plate', v.plate,
    'seats', (select jsonb_agg(jsonb_build_object('seat', s.seat_no, 'name', s.passenger_name, 'phone', s.passenger_phone, 'code', s.code, 'boarded', s.boarded_at is not null) order by s.seat_no) from public.bus_booking_seats s where s.booking_id = b.id and (s.active or b.status in ('annule', 'annule_compagnie'))),
    'bags', coalesce((select jsonb_agg(jsonb_build_object('code', g.code, 'loaded', g.loaded_at is not null, 'returned', g.returned_at is not null) order by g.tagged_at, g.code) from public.bus_bags g where g.booking_id = b.id), '[]'))
  from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id join public.bus_companies c on c.id = d.company_id join public.bus_vehicles v on v.id = d.vehicle_id where b.id = p_booking and public.bus_desk_company(d.id) is not null $$;

-- La caisse d'un jour, par agent.
create or replace function public.bus_desk_report(p_day date) returns table (who text, tickets int, seats int, bags int, cash_fcfa bigint, fee_fcfa bigint, cancelled int)
language sql stable security definer set search_path = public as $$
  with s as (select b.desk_by as w, count(*) filter (where b.status not in ('annule', 'annule_compagnie'))::int t, coalesce(sum((select count(*) from public.bus_booking_seats x where x.booking_id = b.id)) filter (where b.status not in ('annule', 'annule_compagnie')), 0)::int n,
      coalesce(sum(b.cash_fcfa - 2000 * (select count(*) from public.bus_bags g where g.booking_id = b.id and g.cash)) filter (where b.status not in ('annule', 'annule_compagnie')), 0)::bigint c, count(*) filter (where b.status in ('annule', 'annule_compagnie'))::int a
    from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id where d.company_id = public.colis_station() and b.channel = 'guichet' and (b.created_at at time zone 'Africa/Abidjan')::date = p_day group by b.desk_by),
  g as (select g.tagged_by as w, count(*)::int n from public.bus_bags g join public.bus_departures d on d.id = g.departure_id join public.bus_bookings b on b.id = g.booking_id and b.status not in ('annule', 'annule_compagnie') where d.company_id = public.colis_station() and g.cash and (g.tagged_at at time zone 'Africa/Abidjan')::date = p_day group by g.tagged_by)
  select p.full_name, coalesce(s.t, 0), coalesce(s.n, 0), coalesce(g.n, 0), coalesce(s.c, 0) + 2000 * coalesce(g.n, 0), round((coalesce(s.c, 0) + 2000 * coalesce(g.n, 0)) * 0.08)::bigint, coalesce(s.a, 0)
  from s full join g on g.w = s.w join public.profiles p on p.id = coalesce(s.w, g.w) order by 5 desc $$;

-- Billet déplacé sur un autre départ : ses bagages suivent.
create or replace function public.bus_bags_follow() returns trigger
language plpgsql security definer set search_path = public as $$ begin update public.bus_bags set departure_id = new.departure_id, loaded_at = null where booking_id = new.id; return null; end; $$;
create trigger bus_bags_follow after update of departure_id on public.bus_bookings for each row when (new.departure_id <> old.departure_id) execute function public.bus_bags_follow();

-- ========================= FILE D'ATTENTE =========================
create table public.bus_queues (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.bus_companies(id),
  city text not null check (city in ('Abidjan', 'Bouaké', 'Korhogo', 'San Pédro', 'Yamoussoukro')),
  open boolean not null default true,
  unique (company_id, city)
);
create table public.bus_queue_tickets (
  id bigint generated always as identity primary key,
  queue_id uuid not null references public.bus_queues(id),
  day date not null default (now() at time zone 'Africa/Abidjan')::date,
  number int not null,
  topic text not null check (topic in ('billet', 'colis', 'bagage', 'autre')),
  profile_id uuid references public.profiles(id),      -- vide : numéro donné par la gare
  status text not null default 'attente' check (status in ('attente', 'appele', 'servi', 'absent', 'quitte')),
  desk text, called_at timestamptz, closed_at timestamptz, created_at timestamptz not null default now(),
  unique (queue_id, day, number)
);
create index bus_queue_live_idx on public.bus_queue_tickets (queue_id, day, status, number);
create unique index bus_queue_one_idx on public.bus_queue_tickets (queue_id, day, profile_id) where profile_id is not null and status in ('attente', 'appele');
create or replace function public.queue_today() returns date language sql stable set search_path = public as $$ select (now() at time zone 'Africa/Abidjan')::date $$;
create or replace function public.queue_open(p_city text, p_open boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_company uuid := public.colis_station(); v uuid;
begin
  if v_company is null then raise exception 'Réservé à l''équipe de la compagnie'; end if;
  if p_city is null or p_city not in ('Abidjan', 'Bouaké', 'Korhogo', 'San Pédro', 'Yamoussoukro') then raise exception 'Choisissez la ville'; end if;
  insert into public.bus_queues (company_id, city, open) values (v_company, p_city, coalesce(p_open, false)) on conflict (company_id, city) do update set open = excluded.open returning id into v;
  return v;
end;
$$;
create or replace function public.queue_mine() returns table (id uuid, city text, open boolean, waiting int, served int, minutes int)
language sql stable security definer set search_path = public as $$
  select q.id, q.city, q.open, count(t.id) filter (where t.status = 'attente')::int, count(t.id) filter (where t.status = 'servi')::int, round(avg(extract(epoch from t.called_at - t.created_at) / 60) filter (where t.called_at is not null))::int
  from public.bus_queues q left join public.bus_queue_tickets t on t.queue_id = q.id and t.day = public.queue_today() where q.company_id = public.colis_station() group by q.id order by q.city $$;
create or replace function public.queue_take(p_queue uuid, p_topic text) returns int
language plpgsql security definer set search_path = public as $$
declare q public.bus_queues; v_n int; v_staff boolean;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into q from public.bus_queues where id = p_queue for update;               -- verrou : un numéro par personne et par jour
  if q.id is null or not q.open then raise exception 'La file d''attente est fermée'; end if;
  if p_topic is null or p_topic not in ('billet', 'colis', 'bagage', 'autre') then raise exception 'Choisissez un motif'; end if;
  v_staff := q.company_id is not distinct from public.colis_station();
  if not v_staff and not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if not v_staff and exists (select 1 from public.bus_queue_tickets where queue_id = p_queue and day = public.queue_today() and profile_id = auth.uid() and status in ('attente', 'appele')) then raise exception 'Vous avez déjà un numéro'; end if;
  if not v_staff and (select count(*) from public.bus_queue_tickets where queue_id = p_queue and day = public.queue_today() and profile_id = auth.uid()) >= 5 then raise exception 'Cinq numéros par jour au plus : adressez-vous à la gare'; end if;
  select coalesce(max(number), 0) + 1 into v_n from public.bus_queue_tickets where queue_id = p_queue and day = public.queue_today();
  insert into public.bus_queue_tickets (queue_id, number, topic, profile_id) values (p_queue, v_n, p_topic, case when not v_staff then auth.uid() end);
  return v_n;
end;
$$;
create or replace function public.queue_leave(p_queue uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.bus_queue_tickets set status = 'quitte', closed_at = now() where queue_id = p_queue and day = public.queue_today() and profile_id = auth.uid() and status = 'attente';
  if not found then raise exception 'Vous n''avez pas de numéro en attente'; end if;
end;
$$;
-- Appeler le numéro suivant à un guichet : la personne en cours à ce guichet est considérée comme servie.
create or replace function public.queue_next(p_queue uuid, p_desk text, p_topic text default null) returns int
language plpgsql security definer set search_path = public as $$
declare q public.bus_queues; t public.bus_queue_tickets; r record; v_desk text := upper(left(trim(coalesce(p_desk, '')), 8));
begin
  select * into q from public.bus_queues where id = p_queue for update;
  if q.id is null or q.company_id is distinct from public.colis_station() then raise exception 'Réservé à l''équipe de la compagnie'; end if;
  if v_desk = '' then raise exception 'Indiquez votre guichet'; end if;
  update public.bus_queue_tickets set status = 'servi', closed_at = now() where queue_id = p_queue and day = public.queue_today() and status = 'appele' and desk = v_desk;
  select * into t from public.bus_queue_tickets where queue_id = p_queue and day = public.queue_today() and status = 'attente' and (p_topic is null or topic = p_topic) order by number limit 1 for update;
  if t.id is null then return null; end if;
  update public.bus_queue_tickets set status = 'appele', desk = v_desk, called_at = now() where id = t.id;
  perform public.notif_send(t.profile_id, 'file:' || p_queue, 'C''est votre tour : guichet ' || v_desk, 'Numéro ' || t.number, '/file/' || p_queue, true);
  for r in select profile_id, number from public.bus_queue_tickets where queue_id = p_queue and day = public.queue_today() and status = 'attente' order by number offset 1 limit 1 loop
    perform public.notif_send(r.profile_id, 'file:' || p_queue, 'Bientôt votre tour', 'Numéro ' || r.number || ' : une personne avant vous', '/file/' || p_queue, true);
  end loop;
  return t.number;
end;
$$;
create or replace function public.queue_close(p_queue uuid, p_desk text, p_served boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.bus_queues where id = p_queue and company_id = public.colis_station()) then raise exception 'Réservé à l''équipe de la compagnie'; end if;
  update public.bus_queue_tickets set status = case when p_served then 'servi' else 'absent' end, closed_at = now() where queue_id = p_queue and day = public.queue_today() and status = 'appele' and desk = upper(left(trim(coalesce(p_desk, '')), 8));
  if not found then raise exception 'Personne n''est appelé à ce guichet'; end if;
end;
$$;
-- Écran de la gare, lisible sans compte : des numéros, jamais de noms.
create or replace function public.queue_board(p_queue uuid) returns table (company text, city text, open boolean, waiting int, called jsonb)
language sql stable security definer set search_path = public as $$
  select c.name, q.city, q.open, (select count(*)::int from public.bus_queue_tickets t where t.queue_id = q.id and t.day = public.queue_today() and t.status = 'attente'),
    coalesce((select jsonb_agg(jsonb_build_object('number', x.number, 'desk', x.desk) order by x.called_at desc) from (select * from public.bus_queue_tickets t where t.queue_id = q.id and t.day = public.queue_today() and t.status = 'appele' order by t.called_at desc limit 8) x), '[]')
  from public.bus_queues q join public.bus_companies c on c.id = q.company_id where q.id = p_queue $$;
create or replace function public.queue_my_ticket(p_queue uuid) returns table (number int, topic text, status text, desk text, ahead int)
language sql stable security definer set search_path = public as $$
  select t.number, t.topic, t.status, t.desk, (select count(*)::int from public.bus_queue_tickets x where x.queue_id = t.queue_id and x.day = t.day and x.status = 'attente' and x.number < t.number) from public.bus_queue_tickets t
  where t.queue_id = p_queue and t.day = public.queue_today() and t.profile_id = auth.uid() and t.status in ('attente', 'appele') $$;

-- ========================= FACTURE D'ENTREPRISE =========================
create table public.corp_credits (
  company_id uuid primary key references public.fret_companies(id),
  status text not null default 'demande' check (status in ('demande', 'actif', 'refuse', 'suspendu')),
  asked_fcfa bigint not null default 0, limit_fcfa bigint not null default 0 check (limit_fcfa >= 0),
  reason text, note text, asked_at timestamptz not null default now(), decided_at timestamptz, decided_by uuid references public.profiles(id)
);
create table public.corp_invoices (
  id uuid primary key default gen_random_uuid(),
  number text not null unique,
  company_id uuid not null references public.fret_companies(id),
  month date not null, issued_at timestamptz not null default now(), due_on date not null,
  paid_at timestamptz, reminded int not null default 0
);
create index corp_invoices_company_idx on public.corp_invoices (company_id, issued_at desc);
create table public.corp_credit_moves (                -- positif : Transvia avance un achat ; négatif : avoir ou paiement
  id bigint generated always as identity primary key,
  company_id uuid not null references public.fret_companies(id),
  amount_fcfa bigint not null check (amount_fcfa <> 0),
  label text not null, source_id bigint references public.corp_credit_moves(id), invoice_id uuid references public.corp_invoices(id),
  created_at timestamptz not null default now()
);
create index corp_credit_moves_company_idx on public.corp_credit_moves (company_id, created_at);
create index corp_credit_moves_invoice_idx on public.corp_credit_moves (invoice_id);
create or replace function public.corp_invoice_left(p_invoice uuid) returns bigint
language sql stable security definer set search_path = public as $$ select coalesce(sum(amount_fcfa), 0)::bigint from public.corp_credit_moves where invoice_id = p_invoice $$;
-- Ce que l'entreprise peut encore mettre sur sa facture. Une facture en retard bloque tout.
create or replace function public.corp_credit_left(p_company uuid) returns bigint
language sql stable security definer set search_path = public as $$
  select coalesce((select greatest(k.limit_fcfa - coalesce((select sum(m.amount_fcfa) from public.corp_credit_moves m where m.company_id = k.company_id), 0), 0)::bigint from public.corp_credits k
    where k.company_id = p_company and k.status = 'actif' and not exists (select 1 from public.corp_invoices i where i.company_id = k.company_id and i.paid_at is null and i.due_on < public.queue_today())), 0) $$;
-- Avance d'un achat : l'argent passe par le Wallet du propriétaire, puis l'achat se fait comme d'habitude.
create or replace function public.corp_credit_use(p_company uuid, p_owner uuid, p_amount bigint, p_label text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if public.corp_credit_left(p_company) < p_amount then return; end if;               -- pas de plafond suffisant : payé par le Wallet
  perform public.wallet_post(p_owner, p_amount, 'credit_entreprise', 'À facturer en fin de mois — ' || p_label, auth.uid());
  insert into public.corp_credit_moves (company_id, amount_fcfa, label) values (p_company, p_amount, p_label);
end;
$$;
-- Achat remboursé : l'avance est reprise, sauf si sa facture est déjà payée (le remboursement reste alors sur le Wallet).
create or replace function public.corp_credit_back(p_company uuid, p_at timestamptz, p_amount bigint, p_label text) returns void
language plpgsql security definer set search_path = public as $$
declare m public.corp_credit_moves; v bigint; v_owner uuid;
begin
  select * into m from public.corp_credit_moves where company_id = p_company and created_at = p_at and amount_fcfa > 0 for update;
  if m.id is null or exists (select 1 from public.corp_invoices where id = m.invoice_id and paid_at is not null) then return; end if;
  select owner_id into v_owner from public.fret_companies where id = p_company;
  v := least(p_amount, m.amount_fcfa + coalesce((select sum(amount_fcfa) from public.corp_credit_moves where source_id = m.id), 0), (select balance_fcfa from public.wallets where profile_id = v_owner));
  if v <= 0 then return; end if;
  perform public.wallet_post(v_owner, -v, 'credit_entreprise', 'Avoir sur la facture — ' || p_label, null);
  insert into public.corp_credit_moves (company_id, amount_fcfa, label, source_id, invoice_id) values (p_company, -v, 'Avoir — ' || p_label, m.id, m.invoice_id);
  if m.invoice_id is not null and public.corp_invoice_left(m.invoice_id) = 0 then update public.corp_invoices set paid_at = now() where id = m.invoice_id; end if;
end;
$$;
create or replace function public.corp_credit_ask(p_amount bigint, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.fret_companies;
begin
  select * into c from public.fret_companies where owner_id = auth.uid();
  if c.id is null then raise exception 'Réservé au propriétaire de l''entreprise'; end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif' and id_verified) then raise exception 'Faites d''abord vérifier votre identité dans Mon compte'; end if;
  if p_amount is null or p_amount not between 10000 and 50000000 then raise exception 'Plafond de 10 000 à 50 000 000 FCFA'; end if;
  if length(trim(coalesce(p_reason, ''))) < 5 then raise exception 'Expliquez votre besoin en quelques mots'; end if;
  if exists (select 1 from public.corp_credits where company_id = c.id and status = 'demande') then raise exception 'Votre demande est déjà à l''étude'; end if;
  insert into public.corp_credits (company_id, asked_fcfa, reason) values (c.id, p_amount, left(trim(p_reason), 300))
  on conflict (company_id) do update set asked_fcfa = excluded.asked_fcfa, reason = excluded.reason, asked_at = now(), status = case when public.corp_credits.status = 'actif' then 'actif' else 'demande' end;
  perform public.notif_send(p.id, 'facturation:' || c.id, 'Facturation en fin de mois demandée', c.name || ' : ' || public.notif_fcfa(p_amount::int), '/admin/finance') from public.profiles p where p.staff_role in ('finance', 'fondateur');
end;
$$;
create or replace function public.corp_credit_set(p_company uuid, p_limit bigint, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.fret_companies; v_old text; v text;
begin
  perform public.pil_check(array['finance', 'fondateur']);
  select * into c from public.fret_companies where id = p_company; select status into v_old from public.corp_credits where company_id = p_company for update;
  if v_old is null then raise exception 'Cette entreprise n''a rien demandé'; end if;
  if c.owner_id = auth.uid() then raise exception 'Vous ne pouvez pas décider pour votre propre entreprise'; end if;
  if p_limit is null or p_limit not between 0 and 50000000 then raise exception 'Plafond de 0 à 50 000 000 FCFA'; end if;
  if p_limit = 0 and length(trim(coalesce(p_note, ''))) < 3 then raise exception 'Motif obligatoire pour un refus'; end if;
  v := case when p_limit > 0 then 'actif' when v_old = 'demande' then 'refuse' else 'suspendu' end;
  update public.corp_credits set status = v, limit_fcfa = p_limit, note = nullif(left(trim(coalesce(p_note, '')), 300), ''), decided_at = now(), decided_by = auth.uid() where company_id = p_company;
  perform public.log_admin('facturation ' || v, c.owner_id, c.name || ' : ' || p_limit || ' FCFA' || coalesce(' : ' || nullif(trim(p_note), ''), ''));
  perform public.notif_send(c.owner_id, 'facturation:' || p_company, case v when 'actif' then 'Facturation en fin de mois accordée' when 'refuse' then 'Facturation en fin de mois refusée' else 'Facturation en fin de mois suspendue' end, case when v = 'actif' then public.notif_fcfa(p_limit::int) else trim(p_note) end, '/entreprise');
end;
$$;
create or replace function public.corp_invoice_pay(p_invoice uuid) returns bigint
language plpgsql security definer set search_path = public as $$
declare i public.corp_invoices; v bigint;
begin
  select x.* into i from public.corp_invoices x join public.fret_companies c on c.id = x.company_id and c.owner_id = auth.uid() where x.id = p_invoice for update of x;
  if i.id is null then raise exception 'Facture introuvable'; end if;
  if i.paid_at is not null then raise exception 'Cette facture est déjà payée'; end if;
  if not public.sec_pin_ok(auth.uid()) then raise exception 'Code PIN demandé : saisissez-le, puis recommencez'; end if;
  v := public.corp_invoice_left(p_invoice);
  if coalesce((select balance_fcfa from public.wallets where profile_id = auth.uid()), 0) < v then raise exception 'Solde Wallet insuffisant : il faut % FCFA', v; end if;
  if v > 0 then
    perform public.wallet_post(auth.uid(), -v, 'credit_entreprise', 'Facture ' || i.number, auth.uid());
    insert into public.corp_credit_moves (company_id, amount_fcfa, label, invoice_id) values (i.company_id, -v, 'Paiement ' || i.number, i.id);
  end if;
  update public.corp_invoices set paid_at = now() where id = p_invoice;
  return v;
end;
$$;
-- Chaque mois : une facture par entreprise, puis un rappel 3 jours avant l'échéance et un autre si elle est dépassée.
create or replace function public.corp_invoice_run() returns int
language plpgsql security definer set search_path = public as $$
declare r record; v_start timestamptz := date_trunc('month', now() at time zone 'Africa/Abidjan') at time zone 'Africa/Abidjan'; v_month date := ((now() at time zone 'Africa/Abidjan')::date - interval '1 month')::date; v_id uuid; v_no text; v_owner uuid; n int := 0;
begin
  if not public.sys_on() then raise exception 'Réservé à la tâche automatique'; end if;
  perform pg_advisory_xact_lock(hashtext('corp_invoice'));
  v_month := date_trunc('month', v_month)::date;
  for r in select m.company_id, c.owner_id, c.name, sum(m.amount_fcfa) as total from public.corp_credit_moves m join public.fret_companies c on c.id = m.company_id where m.invoice_id is null and m.created_at < v_start group by m.company_id, c.owner_id, c.name having sum(m.amount_fcfa) > 0 loop
    v_no := 'FAC-' || to_char(v_month, 'YYYYMM') || '-' || lpad(((select count(*) from public.corp_invoices where month = v_month) + 1)::text, 4, '0');
    insert into public.corp_invoices (number, company_id, month, due_on) values (v_no, r.company_id, v_month, public.queue_today() + 15) returning id into v_id;
    update public.corp_credit_moves set invoice_id = v_id where company_id = r.company_id and invoice_id is null and created_at < v_start;
    perform public.notif_send(r.owner_id, 'facture:' || v_id, 'Facture à payer : ' || public.notif_fcfa(r.total::int), v_no || ', au plus tard le ' || to_char(public.queue_today() + 15, 'DD/MM'), '/entreprise/facture/' || v_id); n := n + 1;
  end loop;
  for r in select i.*, c.owner_id, c.name from public.corp_invoices i join public.fret_companies c on c.id = i.company_id where i.paid_at is null and ((i.reminded = 0 and i.due_on <= public.queue_today() + 3) or (i.reminded < 2 and i.due_on < public.queue_today())) loop
    update public.corp_invoices set reminded = case when r.due_on < public.queue_today() then 2 else 1 end where id = r.id;
    perform public.notif_send(r.owner_id, 'facture:' || r.id, case when r.due_on < public.queue_today() then 'Facture en retard : ' else 'Facture à payer : ' end || public.notif_fcfa(public.corp_invoice_left(r.id)::int), r.number || ', au plus tard le ' || to_char(r.due_on, 'DD/MM'), '/entreprise/facture/' || r.id);
    if r.due_on < public.queue_today() then perform public.notif_send(p.id, 'facture:' || r.id, 'Facture impayée', r.name || ' : ' || r.number, '/admin/finance') from public.profiles p where p.staff_role in ('finance', 'fondateur'); end if;
  end loop;
  return n;
end;
$$;
-- Pour le propriétaire et les responsables de l'entreprise.
create or replace function public.corp_credit_state(p_company uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('status', k.status, 'asked', k.asked_fcfa, 'limit', k.limit_fcfa, 'left', public.corp_credit_left(k.company_id), 'note', k.note, 'open', coalesce((select sum(amount_fcfa) from public.corp_credit_moves where company_id = k.company_id and invoice_id is null), 0),
    'invoices', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'number', i.number, 'month', i.month, 'due_on', i.due_on, 'paid_at', i.paid_at, 'late', i.paid_at is null and i.due_on < public.queue_today(),
        'amount', (select coalesce(sum(m.amount_fcfa) filter (where m.amount_fcfa > 0 or m.source_id is not null), 0) from public.corp_credit_moves m where m.invoice_id = i.id)) order by i.issued_at desc) from public.corp_invoices i where i.company_id = k.company_id), '[]'))
  from public.corp_credits k where k.company_id = p_company and public.corp_role(p_company, auth.uid()) in ('proprietaire', 'responsable') $$;
create or replace function public.corp_invoice_get(p_invoice uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', i.id, 'number', i.number, 'month', i.month, 'issued_at', i.issued_at, 'due_on', i.due_on, 'paid_at', i.paid_at, 'company', c.name, 'rccm', c.rccm, 'owner', p.full_name, 'mine', c.owner_id = auth.uid(), 'left', case when i.paid_at is null then public.corp_invoice_left(i.id) else 0 end,
    'lines', (select jsonb_agg(jsonb_build_object('at', m.created_at, 'label', m.label, 'amount', m.amount_fcfa) order by m.id) from public.corp_credit_moves m where m.invoice_id = i.id and (m.amount_fcfa > 0 or m.source_id is not null)))
  from public.corp_invoices i join public.fret_companies c on c.id = i.company_id join public.profiles p on p.id = c.owner_id
  where i.id = p_invoice and (public.corp_role(c.id, auth.uid()) in ('proprietaire', 'responsable') or public.staff_role_of(auth.uid())::text in ('finance', 'fondateur')) $$;
create or replace function public.corp_credit_list() returns table (company_id uuid, name text, rccm text, owner text, email text, status text, asked_fcfa bigint, limit_fcfa bigint, used_fcfa bigint, late_fcfa bigint, reason text, note text, asked_at timestamptz, spent_90 bigint, mine boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['finance', 'fondateur']);
  return query select k.company_id, c.name, c.rccm, p.full_name, u.email::text, k.status, k.asked_fcfa, k.limit_fcfa, coalesce((select sum(m.amount_fcfa) from public.corp_credit_moves m where m.company_id = k.company_id), 0)::bigint,
    coalesce((select sum(public.corp_invoice_left(i.id)) from public.corp_invoices i where i.company_id = k.company_id and i.paid_at is null and i.due_on < public.queue_today()), 0)::bigint, k.reason, k.note, k.asked_at,
    coalesce((select sum(o.paid_fcfa - o.returned_fcfa) from public.corp_orders o where o.company_id = k.company_id and o.created_at > now() - interval '90 days'), 0)::bigint, c.owner_id = auth.uid()
  from public.corp_credits k join public.fret_companies c on c.id = k.company_id join public.profiles p on p.id = c.owner_id join auth.users u on u.id = p.id order by k.status = 'demande' desc, 10 desc, k.asked_at desc;
end;
$$;

-- ========================= COMPTABILITÉ =========================
-- Commission du guichet dans la marge ; avances aux entreprises du côté des entrées.
do $$
declare d text; n text;
begin
  d := pg_get_viewdef('public.fin_ops'::regclass, true);
  n := regexp_replace(d, 'WHEN x\.open THEN 0(\s+)ELSE \(?b\.total_fcfa - b\.refunded_fcfa\)? - b\.company_net_fcfa', 'WHEN x.open THEN b.desk_fee_fcfa\1ELSE b.total_fcfa - b.refunded_fcfa - b.company_net_fcfa + b.desk_fee_fcfa');
  if n = d then raise exception 'Lot 30 : vue fin_ops non corrigée'; end if;
  execute 'create or replace view public.fin_ops with (security_invoker = true) as ' || n;
end $$;
drop function public.fin_overview();
create function public.fin_overview()
returns table (recharged_fcfa bigint, team_paid_fcfa bigint, wallets_fcfa bigint, held_fcfa bigint, margin_fcfa bigint, result_fcfa bigint, budget_fcfa bigint, insurance_fcfa bigint, gap_fcfa bigint, entries_gap_fcfa bigint, held jsonb, advantages_fcfa bigint, credit_fcfa bigint, cash_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
declare v_in bigint; v_team bigint; v_w bigint; v_h bigint; v_m bigint; v_e bigint; v_ins bigint; v_a bigint; v_c bigint; v_cash bigint; v_j jsonb;
begin
  perform public.pil_check(array['finance', 'fondateur']);
  select coalesce(sum(amount_fcfa) filter (where kind = 'recharge_simulee'), 0), coalesce(sum(amount_fcfa), 0) into v_in, v_e from public.wallet_entries;
  select coalesce(-sum(amount_fcfa), 0) into v_team from public.fin_moves where kind = 'paiement';
  select coalesce(sum(amount_fcfa), 0) into v_a from public.adv_moves;
  select coalesce(sum(amount_fcfa), 0) into v_c from public.corp_credit_moves;
  select coalesce(sum(b.cash_fcfa), 0) into v_cash from public.bus_bookings b;
  select coalesce(sum(balance_fcfa), 0) into v_w from public.wallets;
  select coalesce(sum(x.h), 0), coalesce(sum(x.m), 0), coalesce(jsonb_agg(jsonb_build_object('service', x.service, 'held', x.h, 'orders', x.n, 'margin', x.m) order by x.h desc, x.service), '[]') into v_h, v_m, v_j
    from (select o.service, sum(o.held)::bigint h, sum(o.margin)::bigint m, count(*) filter (where o.held > 0) n from public.fin_ops o group by o.service) x;
  select coalesce(sum(p.insurance_fcfa), 0) into v_ins from public.colis_parcels p where p.status = 'livre';
  return query select v_in, v_team, v_w, v_h, v_m, v_m - v_team - v_a, public.fin_budget(), v_ins, v_in + v_team + v_a + v_c - v_w - v_h - v_m, v_w - v_e, v_j, v_a, v_c, v_cash;
end;
$$;

-- Fonctions des lots précédents, corrigées sans être réécrites.
do $$
declare x record; d text; n text;
begin
  for x in select * from (values
    ('bus_hold_guard', 'profile_id <> v_who', 'profile_id is distinct from v_who'),
    ('bus_settle', '  if p_release then', E'  if p_status in (''annule'', ''annule_compagnie'') and b.desk_fee_fcfa > 0 then             -- espèces rendues en gare : Transvia rend sa commission\n    perform public.wallet_post(v_owner, b.desk_fee_fcfa, ''commission'', ''Commission rendue '' || b.ref, auth.uid());\n    update public.bus_bookings set desk_fee_fcfa = 0, cash_fcfa = 0 where id = p_booking;\n  end if;\n  if p_release then'),
    ('notif_on_change', '      if v_new or new.status = ''annule'' then', E'      if new.channel = ''guichet'' then null;                  -- vendu par la gare elle-même\n      elsif v_new or new.status = ''annule'' then'),
    ('corp_check', '  if coalesce((select balance_fcfa from public.wallets where profile_id = c.owner_id), 0) < p_amount then', '  if coalesce((select balance_fcfa from public.wallets where profile_id = c.owner_id), 0) < p_amount and (p_service = ''fret'' or public.corp_credit_left(p_company) < p_amount) then'),
    ('corp_buy', E'  if v_owner <> v_uid then\n    perform public.wallet_post(v_owner, -v_total', E'  perform public.corp_credit_use(p_company, v_owner, v_total, v_label);\n  if v_owner <> v_uid then\n    perform public.wallet_post(v_owner, -v_total'),
    ('corp_on_refund', '  update public.corp_orders set returned_fcfa = returned_fcfa + v', E'  perform public.corp_credit_back(k.company_id, k.created_at, v, k.label);\n  update public.corp_orders set returned_fcfa = returned_fcfa + v'),
    ('pil_alerts', 'o.closed_at > now() - interval ''30 days'' group by o.payer_id', 'o.closed_at > now() - interval ''30 days'' and o.payer_id is not null group by o.payer_id'),   -- une vente au guichet n'a pas de compte client
    ('pil_people', 'from public.fin_ops o group by o.payer_id', 'from public.fin_ops o where o.payer_id is not null group by o.payer_id'),
    ('growth_overview', 'from public.fin_ops o group by o.payer_id', 'from public.fin_ops o where o.payer_id is not null group by o.payer_id'),
    ('sys_tick', '''svc_sweep''', '''svc_sweep'', ''corp_invoice_run''')
  ) v(f, a, b) loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = x.f;
    n := replace(d, x.a, x.b);
    if n = d then raise exception 'Lot 30 : % n''a pas été corrigée', x.f; end if;
    execute n;
  end loop;
end $$;

-- ========================= DROITS =========================
alter table public.bus_bags enable row level security; alter table public.bus_queues enable row level security; alter table public.bus_queue_tickets enable row level security;
alter table public.corp_credits enable row level security; alter table public.corp_invoices enable row level security; alter table public.corp_credit_moves enable row level security;
revoke all on public.bus_bags, public.bus_queues, public.bus_queue_tickets, public.corp_credits, public.corp_invoices, public.corp_credit_moves from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname as name from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in (
    'bus_desk_company', 'bus_desk_fee', 'bus_desk_sell', 'bus_desk_cancel', 'bus_desk_find', 'bus_desk_report', 'bus_desk_ticket', 'bus_bag_add', 'bus_bag_info', 'bus_bag_load', 'bus_bag_return', 'bus_bag_list', 'bus_my_bags', 'bus_bags_follow',
    'queue_today', 'queue_open', 'queue_mine', 'queue_take', 'queue_leave', 'queue_next', 'queue_close', 'queue_board', 'queue_my_ticket',
    'corp_invoice_left', 'corp_credit_left', 'corp_credit_use', 'corp_credit_back', 'corp_credit_ask', 'corp_credit_set', 'corp_invoice_pay', 'corp_invoice_run', 'corp_credit_state', 'corp_invoice_get', 'corp_credit_list', 'fin_overview') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.name not in ('bus_desk_company', 'bus_desk_fee', 'bus_bags_follow', 'queue_today', 'corp_invoice_left', 'corp_credit_left', 'corp_credit_use', 'corp_credit_back', 'corp_invoice_run') then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.name = 'queue_board' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
