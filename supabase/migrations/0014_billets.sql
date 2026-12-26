-- Lot 14 — Billets et compagnie : un QR code par voyageur, contrôle à l'embarquement, modification d'un billet,
-- gestion complète des départs, équipe de la compagnie, tableau de bord.

alter table public.bus_companies add column address text;
alter table public.bus_departures add column sales_open boolean not null default true;
alter table public.bus_bookings
  add column fees_fcfa int not null default 0,                -- frais de modification, compris dans total_fcfa
  add column late_change boolean not null default false,      -- modifié à moins de 24 h : remboursement limité à 50 %
  add column free_cancel boolean not null default false;      -- horaire déplacé par la compagnie : annulation remboursée à 100 %
alter table public.bus_booking_seats
  add column code text not null default upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16)),
  add column boarded_at timestamptz;
create unique index bus_seats_code_idx on public.bus_booking_seats (code);

create table public.bus_staff (
  company_id uuid not null references public.bus_companies(id),
  profile_id uuid not null unique references public.profiles(id),      -- une personne travaille pour une seule compagnie
  role text not null check (role in ('gestionnaire', 'gare')),
  created_at timestamptz not null default now(),
  primary key (company_id, profile_id)
);

-- Gérer la compagnie : propriétaire ou gestionnaire. Contrôler un départ : en plus, agent de gare et chauffeur affecté.
create or replace function public.bus_my_company() returns uuid
language sql stable security definer set search_path = public as $$
  select coalesce((select id from public.bus_companies where owner_id = auth.uid()),
                  (select s.company_id from public.bus_staff s join public.profiles p on p.id = s.profile_id and p.status = 'actif' where s.profile_id = auth.uid() and s.role = 'gestionnaire'))
$$;
create or replace function public.bus_can_run(p_departure uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.bus_departures d join public.bus_companies c on c.id = d.company_id
                 where d.id = p_departure and (c.owner_id = auth.uid() or d.driver_id = auth.uid()
                   or exists (select 1 from public.bus_staff s join public.profiles p on p.id = s.profile_id and p.status = 'actif' where s.company_id = c.id and s.profile_id = auth.uid())))
$$;

-- ========================= VOYAGEUR =========================

create or replace function public.bus_departure_info(p_departure uuid)
returns table (id uuid, origin text, destination text, departs_at timestamptz, arrives_at timestamptz, delay_min int, price_fcfa int, on_sale boolean,
               seats int, vehicle text, company text, phone text, address text)
language sql stable security definer set search_path = public as $$
  select d.id, d.origin, d.destination, d.departs_at, d.arrives_at, d.delay_min, d.price_fcfa, d.status = 'programme' and d.sales_open and d.departs_at > now(),
         v.seats, v.model, c.name, c.phone, c.address
    from public.bus_departures d join public.bus_vehicles v on v.id = d.vehicle_id join public.bus_companies c on c.id = d.company_id
   where d.id = p_departure and auth.uid() is not null
$$;

create or replace function public.bus_search(p_origin text, p_destination text, p_day date default null)
returns table (id uuid, company_name text, origin text, destination text, departs_at timestamptz, arrives_at timestamptz,
               delay_min int, price_fcfa int, seats_left int, vehicle_model text)
language sql stable security definer set search_path = public as $$
  select d.id, c.name, d.origin, d.destination, d.departs_at, d.arrives_at, d.delay_min, d.price_fcfa,
         public.bus_seats_left(d.id), v.model
  from public.bus_departures d join public.bus_companies c on c.id = d.company_id join public.bus_vehicles v on v.id = d.vehicle_id
  where auth.uid() is not null and d.status = 'programme' and d.sales_open and d.departs_at > now()
    and (p_origin is null or d.origin = p_origin) and (p_destination is null or d.destination = p_destination)
    and (p_day is null or (d.departs_at at time zone 'Africa/Abidjan')::date = p_day)
    and public.bus_seats_left(d.id) > 0
    and not exists (select 1 from public.profiles p where p.id = c.owner_id and p.status = 'bloque')
    and not exists (select 1 from public.profile_roles r where r.profile_id = c.owner_id and r.role = 'compagnie' and r.status = 'suspendu')
  order by d.departs_at limit 50
$$;

create or replace function public.bus_sales_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not (select sales_open from public.bus_departures where id = new.departure_id) then raise exception 'La vente est suspendue pour ce départ'; end if;
  return new;
end;
$$;
create trigger bus_sales_guard before insert on public.bus_bookings for each row execute function public.bus_sales_guard();

-- Remboursement si le voyageur annule maintenant (les frais de modification restent dus).
create or replace function public.bus_refund_now(p_booking uuid) returns int
language sql stable security definer set search_path = public as $$
  select case when b.status <> 'confirme' or d.status <> 'programme' or d.departs_at <= now() then null
              when b.free_cancel then b.total_fcfa
              when d.departs_at - now() >= interval '24 hours' and not b.late_change then b.total_fcfa - b.fees_fcfa
              when d.departs_at - now() >= interval '6 hours' then round((b.total_fcfa - b.fees_fcfa) * 0.5)::int
              else 0 end
    from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id where b.id = p_booking
$$;
create or replace function public.bus_cancel_booking(p_booking uuid) returns int
language plpgsql security definer set search_path = public as $$
declare b public.bus_bookings; d public.bus_departures; v_refund int;
begin
  select * into b from public.bus_bookings where id = p_booking for update;
  if not found or b.passenger_id is distinct from auth.uid() then raise exception 'Billet introuvable'; end if;
  if b.status <> 'confirme' then raise exception 'Ce billet ne peut plus être annulé'; end if;
  select * into d from public.bus_departures where id = b.departure_id;
  if d.status <> 'programme' or d.departs_at <= now() then raise exception 'Le départ est déjà parti'; end if;
  v_refund := public.bus_refund_now(p_booking);
  perform public.bus_settle(p_booking, v_refund, 'annule', true);     -- les sièges sont remis en vente
  return v_refund;
end;
$$;

-- Frais de modification : null si elle n'est plus possible.
create or replace function public.bus_change_fee(p_booking uuid) returns int
language sql stable security definer set search_path = public as $$
  select case when b.status <> 'confirme' or d.status <> 'programme' or d.departs_at <= now() then null when b.free_cancel or d.departs_at - now() >= interval '24 hours' then 0
              when d.departs_at - now() >= interval '6 hours' then 1000 end
    from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id where b.id = p_booking
$$;

create or replace function public.bus_my_bookings()
returns table (id uuid, ref text, status bus_booking_status, total_fcfa int, fees_fcfa int, refunded_fcfa int, baggage_extra int, created_at timestamptz, departure_id uuid,
               origin text, destination text, departs_at timestamptz, arrives_at timestamptz, delay_min int, company text, phone text, address text, vehicle text, plate text,
               free_cancel boolean, refund_now int, change_fee int)
language sql stable security definer set search_path = public as $$
  select b.id, b.ref, b.status, b.total_fcfa, b.fees_fcfa, b.refunded_fcfa, b.baggage_extra, b.created_at, d.id, d.origin, d.destination, d.departs_at, d.arrives_at, d.delay_min,
         c.name, c.phone, c.address, v.model, v.plate, b.free_cancel, public.bus_refund_now(b.id), public.bus_change_fee(b.id)
    from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id join public.bus_companies c on c.id = d.company_id join public.bus_vehicles v on v.id = d.vehicle_id
   where b.passenger_id = auth.uid() order by b.created_at desc limit 100
$$;

-- Un billet par voyageur ; le code n'est lisible que par l'acheteur.
create or replace function public.bus_tickets(p_booking uuid) returns table (seat_no int, passenger_name text, code text, boarded_at timestamptz)
language sql stable security definer set search_path = public as $$
  select s.seat_no, s.passenger_name, s.code, s.boarded_at from public.bus_booking_seats s join public.bus_bookings b on b.id = s.booking_id
   where b.id = p_booking and b.passenger_id = auth.uid() and s.active order by s.seat_no
$$;

-- Calcul d'une modification (interne) : nouveau départ de la même liaison, ou autres sièges.
-- À moins de 24 h : 1 000 FCFA de frais et une différence de prix en baisse n'est pas rendue.
create or replace function public.bus_change_calc(p_booking uuid, p_departure uuid, p_seats int[]) returns table (fee int, diff int)
language plpgsql stable security definer set search_path = public as $$
declare b public.bus_bookings; o public.bus_departures; d public.bus_departures; v_cap int; v_old int[]; v_seat int; v_owner uuid; v_fee int; v_diff int; v_win int;
begin
  select * into b from public.bus_bookings where id = p_booking;
  if not found or b.passenger_id is distinct from auth.uid() then raise exception 'Billet introuvable'; end if;
  v_fee := public.bus_change_fee(p_booking);
  if v_fee is null then raise exception 'Ce billet ne peut plus être modifié : la modification s''arrête 6 h avant le départ'; end if;
  select * into o from public.bus_departures where id = b.departure_id;
  select * into d from public.bus_departures where id = p_departure;
  if not found or d.origin <> o.origin or d.destination <> o.destination then raise exception 'Choisissez un départ de la même liaison'; end if;
  if d.id <> o.id then
    if d.status <> 'programme' or not d.sales_open or d.departs_at <= now() then raise exception 'Ce départ n''est plus disponible'; end if;
    select owner_id into v_owner from public.bus_companies where id = d.company_id;
    if exists (select 1 from public.profiles where id = v_owner and status = 'bloque') or exists (select 1 from public.profile_roles where profile_id = v_owner and role = 'compagnie' and status = 'suspendu') then raise exception 'Ce départ n''est plus disponible'; end if;
  end if;
  select array_agg(seat_no order by seat_no) into v_old from public.bus_booking_seats where booking_id = p_booking and active;
  if coalesce(cardinality(p_seats), 0) <> cardinality(v_old) or (select count(distinct x) from unnest(p_seats) x) <> cardinality(v_old) then raise exception 'Choisissez % siège(s)', cardinality(v_old); end if;
  if d.id = o.id and (select array_agg(x order by x) from unnest(p_seats) x) = v_old then raise exception 'Rien n''a changé : choisissez un autre départ ou un autre siège'; end if;
  select seats into v_cap from public.bus_vehicles where id = d.vehicle_id;
  foreach v_seat in array p_seats loop
    if v_seat is null or v_seat < 1 or v_seat > v_cap then raise exception 'Siège % invalide', v_seat; end if;
    if exists (select 1 from public.bus_booking_seats where departure_id = d.id and seat_no = v_seat and active and booking_id <> p_booking) then raise exception 'Le siège % est déjà réservé', v_seat; end if;
  end loop;
  select count(*) into v_win from unnest(p_seats) x where ((x - 1) % 4) + 1 in (1, 4);
  if d.id = o.id then v_diff := 500 * (v_win - (select count(*)::int from unnest(v_old) x where ((x - 1) % 4) + 1 in (1, 4)));     -- même départ : le prix payé ne bouge pas
  else v_diff := d.price_fcfa * cardinality(v_old) + 500 * v_win + 2000 * b.baggage_extra - (b.total_fcfa - b.fees_fcfa); end if;
  if v_fee > 0 then v_diff := greatest(v_diff, 0); end if;
  return query select v_fee, v_diff;
end;
$$;
create or replace function public.bus_change_quote(p_booking uuid, p_departure uuid, p_seats int[]) returns table (fee int, diff int)
language sql stable security definer set search_path = public as $$ select * from public.bus_change_calc(p_booking, p_departure, p_seats) $$;

create or replace function public.bus_change(p_booking uuid, p_departure uuid, p_seats int[], p_expected int) returns int
language plpgsql security definer set search_path = public as $$
declare b public.bus_bookings; q record; v_pay int; v_old uuid; v_ids uuid[]; v_sorted int[]; v_label text; v_owner_old uuid; v_owner_new uuid;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Compte bloqué'; end if;
  select departure_id into v_old from public.bus_bookings where id = p_booking and passenger_id = auth.uid();
  if not found then raise exception 'Billet introuvable'; end if;
  perform 1 from public.bus_departures where id in (v_old, p_departure) order by id for update;     -- même ordre de verrou partout
  select * into b from public.bus_bookings where id = p_booking for update;
  if b.departure_id <> v_old then raise exception 'Ce billet vient d''être modifié : rechargez la page'; end if;
  select * into q from public.bus_change_calc(p_booking, p_departure, p_seats);
  v_pay := q.fee + q.diff;
  if v_pay is distinct from p_expected then raise exception 'Le montant a changé : vérifiez-le de nouveau'; end if;
  select 'Modification ' || b.ref || ' — ' || origin || ' → ' || destination into v_label from public.bus_departures where id = p_departure;
  if v_pay > 0 then
    if (select balance_fcfa from public.wallets where profile_id = auth.uid()) < v_pay then raise exception 'Solde Wallet insuffisant : il faut % FCFA', v_pay; end if;
    perform public.wallet_post(auth.uid(), -v_pay, 'paiement', v_label, auth.uid());
  elsif v_pay < 0 then perform public.wallet_post(auth.uid(), -v_pay, 'remboursement', v_label, auth.uid());
  end if;
  select array_agg(x order by x) into v_sorted from unnest(p_seats) x;
  -- Chaque voyageur garde son nom et reçoit un nouveau code : l'ancien QR ne marche plus.
  select array_agg(id order by seat_no) into v_ids from public.bus_booking_seats where booking_id = p_booking and active;
  update public.bus_booking_seats set active = false where id = any (v_ids);
  for i in 1..cardinality(v_ids) loop
    update public.bus_booking_seats set departure_id = p_departure, seat_no = v_sorted[i], active = true, code = upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16)) where id = v_ids[i];
  end loop;
  update public.bus_bookings set departure_id = p_departure, total_fcfa = total_fcfa + v_pay, fees_fcfa = fees_fcfa + q.fee, late_change = late_change or q.fee > 0,
         free_cancel = free_cancel and p_departure = v_old, updated_at = now() where id = p_booking;
  if p_departure <> v_old then
    select c.owner_id into v_owner_old from public.bus_departures d join public.bus_companies c on c.id = d.company_id where d.id = v_old;
    select c.owner_id into v_owner_new from public.bus_departures d join public.bus_companies c on c.id = d.company_id where d.id = p_departure;
    if v_owner_old <> v_owner_new then perform public.notif_send(v_owner_old, 'autocar-parti:' || p_booking, 'Un voyageur a changé de départ', b.ref || ' : son siège est de nouveau en vente', '/autocar/compagnie'); end if;
    perform public.notif_send(v_owner_new, 'autocar:' || p_booking, 'Billet déplacé sur un de vos départs', v_label, '/autocar/compagnie');
  end if;
  return v_pay;
end;
$$;

-- ========================= CONTRÔLE =========================

-- Embarque un siège (p_seat) ou tous ceux du billet. Interne.
create or replace function public.bus_board_seats(p_booking uuid, p_seat uuid) returns int
language plpgsql security definer set search_path = public as $$
declare b public.bus_bookings; d public.bus_departures; v_n int;
begin
  select * into b from public.bus_bookings where id = p_booking for update;
  select * into d from public.bus_departures where id = b.departure_id;
  if d.status <> 'programme' then raise exception 'Embarquement fermé'; end if;
  if now() < d.departs_at - interval '2 hours' then raise exception 'Embarquement ouvert 2 h avant le départ'; end if;
  if b.status not in ('confirme', 'embarque') then raise exception 'Billet refusé : annulé'; end if;
  update public.bus_booking_seats set boarded_at = now() where booking_id = p_booking and active and boarded_at is null and (p_seat is null or id = p_seat);
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Billet déjà embarqué'; end if;
  update public.bus_bookings set status = 'embarque', updated_at = now() where id = p_booking and status = 'confirme';
  return v_n;
end;
$$;
create or replace function public.bus_board(p_departure uuid, p_ref text) returns text
language plpgsql security definer set search_path = public as $$
declare b public.bus_bookings;
begin
  if not public.bus_can_run(p_departure) then raise exception 'Réservé au chauffeur ou à la compagnie du départ'; end if;
  select * into b from public.bus_bookings where ref = upper(trim(p_ref));
  if not found or b.departure_id <> p_departure then raise exception 'Billet refusé : ne correspond pas à ce départ'; end if;
  perform public.bus_board_seats(b.id, null);
  return 'Valide';
end;
$$;

-- Lecture d'un QR : l'état du billet, seulement pour qui contrôle ce départ.
create or replace function public.bus_check(p_code text)
returns table (departure_id uuid, origin text, destination text, departs_at timestamptz, ref text, seat_no int, passenger_name text, boarded_at timestamptz, verdict text)
language sql stable security definer set search_path = public as $$
  select d.id, d.origin, d.destination, d.departs_at, b.ref, s.seat_no, s.passenger_name, s.boarded_at,
         case when not s.active or b.status in ('annule', 'annule_compagnie') then 'annule' when s.boarded_at is not null then 'deja' when d.status <> 'programme' then 'ferme'
              when now() < d.departs_at - interval '2 hours' then 'trop_tot' else 'valide' end
    from public.bus_booking_seats s join public.bus_bookings b on b.id = s.booking_id join public.bus_departures d on d.id = s.departure_id
   where s.code = upper(trim(p_code)) and public.bus_can_run(d.id)
$$;
create or replace function public.bus_board_code(p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare s public.bus_booking_seats;
begin
  select * into s from public.bus_booking_seats where code = upper(trim(p_code));
  if not found or not public.bus_can_run(s.departure_id) then raise exception 'Billet inconnu, ou d''un départ que vous ne contrôlez pas'; end if;
  if not s.active then raise exception 'Billet refusé : annulé'; end if;
  perform public.bus_board_seats(s.booking_id, s.id);
  return 'Siège ' || s.seat_no || ' : ' || s.passenger_name || ' embarqué';
end;
$$;

drop function public.bus_manifest(uuid);
create function public.bus_manifest(p_departure uuid)
returns table (booking_ref text, seat_no int, passenger_name text, passenger_phone text, status bus_booking_status, baggage_extra int, boarded_at timestamptz)
language sql stable security definer set search_path = public as $$
  select b.ref, s.seat_no, s.passenger_name, s.passenger_phone, b.status, b.baggage_extra, s.boarded_at
  from public.bus_booking_seats s join public.bus_bookings b on b.id = s.booking_id
  where s.departure_id = p_departure and s.active and (public.bus_can_run(p_departure) or public.is_staff()) and b.status <> 'annule' and b.status <> 'annule_compagnie'
  order by s.seat_no
$$;

-- ========================= COMPAGNIE =========================

create or replace function public.bus_my_space() returns table (id uuid, name text, phone text, address text, my_role text)
language sql stable security definer set search_path = public as $$
  select c.id, c.name, c.phone, c.address, 'proprietaire' from public.bus_companies c where c.owner_id = auth.uid()
  union all
  select c.id, c.name, c.phone, c.address, s.role from public.bus_staff s join public.bus_companies c on c.id = s.company_id
   where s.profile_id = auth.uid() and c.owner_id <> auth.uid() and not exists (select 1 from public.bus_companies x where x.owner_id = auth.uid())
$$;
create or replace function public.bus_company_profile(p_name text, p_phone text, p_address text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if length(trim(coalesce(p_name, ''))) not between 2 and 80 then raise exception 'Nom de la compagnie obligatoire'; end if;
  update public.bus_companies set name = trim(p_name), phone = left(nullif(trim(coalesce(p_phone, '')), ''), 30), address = left(nullif(trim(coalesce(p_address, '')), ''), 200) where owner_id = auth.uid();
  if not found then raise exception 'Réservé au propriétaire de la compagnie'; end if;
end;
$$;
create or replace function public.bus_team_add(p_email text, p_role text) returns void
language plpgsql security definer set search_path = public as $$
declare v_company uuid; v_who uuid;
begin
  select id into v_company from public.bus_companies where owner_id = auth.uid();
  if v_company is null then raise exception 'Réservé au propriétaire de la compagnie'; end if;
  if p_role is null or p_role not in ('gestionnaire', 'gare') then raise exception 'Choisissez un rôle'; end if;
  select id into v_who from auth.users where lower(email) = lower(trim(p_email));
  if v_who is null then raise exception 'Aucun compte Transvia avec cet e-mail : la personne doit d''abord s''inscrire'; end if;
  if v_who = auth.uid() then raise exception 'Vous êtes déjà propriétaire'; end if;
  if exists (select 1 from public.bus_companies where owner_id = v_who) or exists (select 1 from public.bus_staff where profile_id = v_who and company_id <> v_company) then raise exception 'Cette personne travaille déjà pour une autre compagnie'; end if;
  insert into public.bus_staff (company_id, profile_id, role) values (v_company, v_who, p_role) on conflict (company_id, profile_id) do update set role = excluded.role;
  perform public.notif_send(v_who, 'equipe:' || v_company, 'Vous rejoignez l''équipe d''une compagnie', (select name from public.bus_companies where id = v_company), '/autocar/compagnie');
end;
$$;
create or replace function public.bus_team_remove(p_profile uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from public.bus_staff s using public.bus_companies c where c.id = s.company_id and c.owner_id = auth.uid() and s.profile_id = p_profile;
  if not found then raise exception 'Personne introuvable dans votre équipe'; end if;
end;
$$;
create or replace function public.bus_remove_driver(p_driver uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_company uuid := public.bus_my_company();
begin
  if exists (select 1 from public.bus_departures where company_id = v_company and driver_id = p_driver and status in ('programme', 'en_route')) then raise exception 'Ce chauffeur a encore un départ : affectez d''abord quelqu''un d''autre'; end if;
  delete from public.bus_drivers where company_id = v_company and profile_id = p_driver;
  if not found then raise exception 'Chauffeur introuvable'; end if;
end;
$$;
create or replace function public.bus_company_people() returns table (id uuid, full_name text, phone text, kind text)
language sql stable security definer set search_path = public as $$
  select p.id, p.full_name, p.phone, 'chauffeur' from public.bus_drivers d join public.profiles p on p.id = d.profile_id where d.company_id = public.bus_my_company()
  union all
  select p.id, p.full_name, p.phone, s.role from public.bus_staff s join public.profiles p on p.id = s.profile_id where s.company_id = public.bus_my_company()
  order by 4, 2
$$;

create or replace function public.bus_company_departures()
returns table (id uuid, origin text, destination text, departs_at timestamptz, arrives_at timestamptz, price_fcfa int, status bus_departure_status, delay_min int, sales_open boolean,
               vehicle_id uuid, plate text, seats int, sold int, boarded int, driver_id uuid, driver_name text, amount_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select d.id, d.origin, d.destination, d.departs_at, d.arrives_at, d.price_fcfa, d.status, d.delay_min, d.sales_open, v.id, v.plate, v.seats,
         (select count(*)::int from public.bus_booking_seats s where s.departure_id = d.id and s.active), (select count(s.boarded_at)::int from public.bus_booking_seats s where s.departure_id = d.id and s.active),
         d.driver_id, p.full_name, coalesce((select sum(b.total_fcfa - b.refunded_fcfa) from public.bus_bookings b where b.departure_id = d.id), 0)
    from public.bus_departures d join public.bus_vehicles v on v.id = d.vehicle_id left join public.profiles p on p.id = d.driver_id
   where d.company_id = (select id from public.bus_my_space())
   order by (d.status in ('programme', 'en_route')) desc, case when d.status in ('programme', 'en_route') then d.departs_at end, d.departs_at desc limit 60
$$;

create or replace function public.bus_company_stats(p_days int default 30)
returns table (done int, seats_done int, sold_done int, net_fcfa bigint, commission_fcfa bigint, refunded_fcfa bigint, upcoming int, sold_upcoming int, held_fcfa bigint)
language sql stable security definer set search_path = public as $$
  with d as (select x.id, x.status, v.seats, (select count(*) from public.bus_booking_seats s where s.departure_id = x.id and s.active) sold
               from public.bus_departures x join public.bus_vehicles v on v.id = x.vehicle_id
              where x.company_id = public.bus_my_company() and (x.status in ('programme', 'en_route') or x.departs_at > now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 366)))),
       b as (select k.*, d.status dep from public.bus_bookings k join d on d.id = k.departure_id)
  select (select count(*)::int from d where status = 'termine'), (select coalesce(sum(seats), 0)::int from d where status = 'termine'), (select coalesce(sum(sold), 0)::int from d where status = 'termine'),
         (select coalesce(sum(company_net_fcfa), 0) from b), (select coalesce(sum(commission_fcfa), 0) from b), (select coalesce(sum(refunded_fcfa), 0) from b),
         (select count(*)::int from d where status in ('programme', 'en_route')), (select coalesce(sum(sold), 0)::int from d where status in ('programme', 'en_route')),
         (select coalesce(sum(total_fcfa), 0) from b where status in ('confirme', 'embarque'))
   where public.bus_my_company() is not null
$$;

create or replace function public.bus_set_sales(p_departure uuid, p_open boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.bus_departures set sales_open = coalesce(p_open, true) where id = p_departure and company_id = public.bus_my_company() and status = 'programme';
  if not found then raise exception 'Départ introuvable ou déjà parti'; end if;
end;
$$;

-- Modifier un départ. Les billets vendus gardent leur prix ; un horaire déplacé d'une heure ou plus ouvre droit au remboursement intégral.
create or replace function public.bus_update_departure(p_departure uuid, p_vehicle uuid, p_departs_at timestamptz, p_arrives_at timestamptz, p_price int) returns int
language plpgsql security definer set search_path = public as $$
declare d public.bus_departures; v public.bus_vehicles; r record; v_n int := 0; v_moved boolean;
begin
  select * into d from public.bus_departures where id = p_departure for update;
  if not found or d.company_id is distinct from public.bus_my_company() then raise exception 'Départ introuvable'; end if;
  if d.status <> 'programme' or d.departs_at <= now() then raise exception 'Ce départ ne peut plus être modifié'; end if;
  if p_departs_at is null or p_arrives_at is null or p_arrives_at <= p_departs_at then raise exception 'L''arrivée doit suivre le départ'; end if;
  if p_departs_at <> d.departs_at and p_departs_at < now() + interval '30 minutes' then raise exception 'Le départ doit être dans plus de 30 minutes'; end if;
  if p_price is null or p_price < 500 or p_price > 200000 then raise exception 'Prix de 500 à 200 000 FCFA'; end if;
  select * into v from public.bus_vehicles where id = p_vehicle and company_id = d.company_id;
  if not found or not v.approved then raise exception 'Choisissez un autocar approuvé de votre compagnie'; end if;
  if p_vehicle <> d.vehicle_id then
    if v.seats < (select coalesce(max(seat_no), 0) from public.bus_booking_seats where departure_id = p_departure and active) then raise exception 'Cet autocar est trop petit : des sièges déjà vendus n''y existent pas'; end if;
    if cardinality(public.doc_blocked(public.doc_vehicle_owner(p_vehicle), 'vehicule', p_vehicle::text)) > 0 then raise exception 'Les papiers de cet autocar sont expirés ou refusés'; end if;
  end if;
  v_moved := p_departs_at <> d.departs_at;
  update public.bus_departures set vehicle_id = p_vehicle, departs_at = p_departs_at, arrives_at = p_arrives_at, price_fcfa = p_price, delay_min = case when v_moved then 0 else delay_min end where id = p_departure;
  if v_moved then
    for r in update public.bus_bookings set free_cancel = free_cancel or abs(extract(epoch from (p_departs_at - d.departs_at))) >= 3600, updated_at = now()
              where departure_id = p_departure and status = 'confirme' returning id, passenger_id, ref, free_cancel loop
      v_n := v_n + 1;
      perform public.notif_send(r.passenger_id, 'autocar:' || r.id, 'Nouvel horaire : départ le ' || public.notif_at(p_departs_at),
        d.origin || ' → ' || d.destination || ' (' || r.ref || ')' || case when r.free_cancel then '. Vous pouvez annuler et être remboursé à 100 %' else '' end, '/autocar/billets');
    end loop;
    for r in select id, sender_id, ref from public.colis_parcels where departure_id = p_departure and status in ('enregistre', 'depose') loop
      perform public.notif_send(r.sender_id, 'colis:' || r.id, 'Votre colis partira le ' || public.notif_at(p_departs_at), 'Colis ' || r.ref || ', ' || d.origin || ' → ' || d.destination, '/colis');
    end loop;
    perform public.notif_send(d.driver_id, 'depart:' || p_departure, 'Horaire modifié : départ le ' || public.notif_at(p_departs_at), d.origin || ' → ' || d.destination, '/autocar/chauffeur');
  end if;
  return v_n;
end;
$$;

-- Un autocar ou un chauffeur ne peut pas être sur deux trajets en même temps.
create or replace function public.bus_overlap_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from public.bus_departures x where x.id <> new.id and x.vehicle_id = new.vehicle_id and x.status in ('programme', 'en_route') and x.departs_at < new.arrives_at and x.arrives_at > new.departs_at) then
    raise exception 'Cet autocar est déjà pris sur un autre départ à ces horaires';
  end if;
  if new.driver_id is not null and exists (select 1 from public.bus_departures x where x.id <> new.id and x.driver_id = new.driver_id and x.status in ('programme', 'en_route') and x.departs_at < new.arrives_at and x.arrives_at > new.departs_at) then
    raise exception 'Ce chauffeur est déjà pris sur un autre départ à ces horaires';
  end if;
  return new;
end;
$$;
create trigger bus_overlap_insert before insert on public.bus_departures for each row execute function public.bus_overlap_guard();
create trigger bus_overlap_update before update on public.bus_departures for each row
  when (new.vehicle_id is distinct from old.vehicle_id or new.driver_id is distinct from old.driver_id or new.departs_at is distinct from old.departs_at or new.arrives_at is distinct from old.arrives_at) execute function public.bus_overlap_guard();

-- ---------- Correction du lot 13 : l'équipe voit qu'un SOS a été annulé ----------
create or replace function public.sec_sos_cancel() returns void
language plpgsql security definer set search_path = public as $$
declare v_id uuid; r record;
begin
  update public.sec_sos set status = 'annulee', lat = null, lng = null, accuracy_m = null, updated_at = now() where profile_id = auth.uid() and status = 'ouverte' returning id into v_id;
  if v_id is null then return; end if;
  for r in select id from public.profiles where staff_role in ('admin', 'fondateur') loop
    begin
      perform public.notif_send(r.id, 'sos:' || v_id, 'SOS annulé : ' || coalesce((select nullif(full_name, '') from public.profiles where id = auth.uid()), 'un utilisateur'), 'La personne a indiqué être en sécurité', '/admin/securite', true);
    exception when others then raise warning 'notification SOS en échec : %', sqlerrm;
    end;
  end loop;
end;
$$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in
    ('bus_departure_info', 'bus_sales_guard', 'bus_refund_now', 'bus_change_fee', 'bus_my_bookings', 'bus_tickets', 'bus_change_calc', 'bus_change_quote', 'bus_change', 'bus_board_seats', 'bus_check', 'bus_board_code',
     'bus_manifest', 'bus_my_space', 'bus_company_profile', 'bus_team_add', 'bus_team_remove', 'bus_remove_driver', 'bus_company_people', 'bus_company_departures', 'bus_company_stats', 'bus_set_sales', 'bus_update_departure', 'bus_overlap_guard') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('bus_sales_guard', 'bus_refund_now', 'bus_change_fee', 'bus_change_calc', 'bus_board_seats', 'bus_overlap_guard') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
alter table public.bus_staff enable row level security;
revoke all on public.bus_staff from anon, authenticated;
-- Le code d'un billet ne se lit que par bus_tickets().
revoke select on public.bus_booking_seats from anon, authenticated;
grant select (id, booking_id, departure_id, seat_no, passenger_name, passenger_phone, active, boarded_at) on public.bus_booking_seats to authenticated;
