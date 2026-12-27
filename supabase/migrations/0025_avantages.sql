-- Lot 20 — points de fidélité, parrainage et codes promo.
-- Principe : Transvia paie l'avantage. Le chauffeur, la compagnie ou le loueur reçoit toujours son prix entier.
-- Hypothèses à valider : 1 point par 100 FCFA dépensés sur une opération terminée ; Argent à 2 000 points et Or à 5 000 points sur 12 mois (seuils du démonstrateur) ;
-- 100 points valent 100, 125 ou 150 FCFA selon le niveau ; parrainage 500 + 500 FCFA quand le proche a dépensé 10 000 FCFA.
-- La remise Or de 10 % du démonstrateur n'est pas reprise : elle coûterait plus que la commission de 8 %.

-- ========================= TABLES =========================
create table public.adv_settings (
  id boolean primary key default true check (id),
  points_on boolean not null default true,
  ref_on boolean not null default true,
  ref_sponsor_fcfa int not null default 500 check (ref_sponsor_fcfa between 0 and 10000),
  ref_friend_fcfa int not null default 500 check (ref_friend_fcfa between 0 and 10000),
  ref_min_fcfa int not null default 10000 check (ref_min_fcfa between 1000 and 1000000),
  ref_month_max int not null default 10 check (ref_month_max between 1 and 1000),
  monthly_budget_fcfa bigint not null default 500000 check (monthly_budget_fcfa between 0 and 1000000000)      -- points convertis et parrainages
);
insert into public.adv_settings default values;
create table public.adv_moves (                          -- ce que Transvia offre (positif) ou reprend (négatif)
  id bigint generated always as identity primary key,
  profile_id uuid not null references public.profiles(id),
  kind text not null check (kind in ('promo', 'points', 'parrainage')),
  amount_fcfa bigint not null check (amount_fcfa <> 0),
  points int not null default 0 check (points >= 0),
  label text not null,
  created_at timestamptz not null default now()
);
create index adv_moves_profile_idx on public.adv_moves (profile_id);
create index adv_moves_at_idx on public.adv_moves (created_at);
create trigger adv_moves_immutable before update or delete on public.adv_moves for each row execute function public.wallet_entries_immutable();
create table public.adv_codes (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[A-Z0-9]{4,20}$'),
  name text not null,
  percent int check (percent between 1 and 50),
  amount_fcfa int check (amount_fcfa between 100 and 100000),
  max_fcfa int not null check (max_fcfa between 100 and 100000),        -- réduction maximum par achat
  min_fcfa int not null default 0 check (min_fcfa between 0 and 10000000),
  services text[] not null,
  first_only boolean not null default false,
  per_person int not null default 1 check (per_person between 1 and 100),
  budget_fcfa bigint not null check (budget_fcfa between 100 and 1000000000),
  starts_on date not null, ends_on date not null,
  listed boolean not null default false,                 -- affiché sur la page Mes avantages
  status text not null default 'brouillon' check (status in ('brouillon', 'a_valider', 'active', 'refusee', 'terminee')),
  note text,
  author_id uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  check ((percent is null) <> (amount_fcfa is null)), check (ends_on >= starts_on)
);
create table public.adv_uses (
  service text not null,
  op_id uuid not null,
  code_id uuid not null references public.adv_codes(id),
  profile_id uuid not null references public.profiles(id),
  base_fcfa bigint not null check (base_fcfa > 0),
  discount_fcfa bigint not null check (discount_fcfa > 0),
  returned_fcfa bigint not null default 0,
  created_at timestamptz not null default now(),
  primary key (service, op_id)
);
create index adv_uses_code_idx on public.adv_uses (code_id, profile_id);
create index adv_uses_profile_idx on public.adv_uses (profile_id);
create table public.adv_refcodes (profile_id uuid primary key references public.profiles(id) on delete cascade, code text not null unique);
create table public.adv_referrals (
  friend_id uuid primary key references public.profiles(id) on delete cascade,
  sponsor_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  check (friend_id <> sponsor_id)
);
create index adv_referrals_sponsor_idx on public.adv_referrals (sponsor_id, paid_at);
do $$
declare t text;
begin
  foreach t in array array['adv_settings', 'adv_moves', 'adv_codes', 'adv_uses', 'adv_refcodes', 'adv_referrals'] loop
    execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ========================= COMMUN =========================
create or replace function public.adv_give(p_profile uuid, p_kind text, p_amount bigint, p_label text, p_points int default 0) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.wallet_post(p_profile, p_amount, 'avantage', p_label, p_profile);
  insert into public.adv_moves (profile_id, kind, amount_fcfa, points, label) values (p_profile, p_kind, p_amount, p_points, p_label);
end;
$$;
-- Reste du budget mensuel des points et du parrainage. Verrou : deux personnes ne dépassent pas ensemble le budget.
create or replace function public.adv_left() returns bigint
language plpgsql security definer set search_path = public as $$
begin
  perform pg_advisory_xact_lock(hashtext('adv_budget'));
  return (select monthly_budget_fcfa from public.adv_settings) - coalesce((select sum(amount_fcfa) from public.adv_moves where kind <> 'promo' and public.corp_month(created_at) = public.corp_month(now())), 0);
end;
$$;
-- Vraie dépense d'une personne sur ses opérations terminées : sans les remboursements, les réductions, ni ce que paie une entreprise.
create or replace function public.adv_net(p_profile uuid, p_since timestamptz default null) returns table (net_fcfa bigint, points bigint)
language sql stable security definer set search_path = public as $$
  select coalesce(sum(x.n), 0)::bigint, coalesce(sum(x.n / 100), 0)::bigint from (
    select greatest(o.paid - o.refunded - coalesce(u.discount_fcfa - u.returned_fcfa, 0), 0)::bigint n from public.fin_ops o left join public.adv_uses u on u.service = o.service and u.op_id = o.id
    where o.payer_id = p_profile and o.state = 'termine' and (p_since is null or o.closed_at > p_since)
      and not exists (select 1 from public.corp_orders k where k.service = o.service and k.op_id = o.id) and not (o.service = 'fret' and exists (select 1 from public.fret_missions f where f.id = o.id and f.company_id is not null))) x
$$;
create or replace function public.adv_level(p_points bigint) returns text language sql immutable set search_path = public as $$ select case when p_points >= 5000 then 'or' when p_points >= 2000 then 'argent' else 'bronze' end $$;
create or replace function public.adv_rate(p_level text) returns int language sql immutable set search_path = public as $$ select case p_level when 'or' then 150 when 'argent' then 125 else 100 end $$;
create or replace function public.adv_balance(p_profile uuid) returns bigint
language sql stable security definer set search_path = public as $$ select greatest((select points from public.adv_net(p_profile)) - coalesce((select sum(points) from public.adv_moves where profile_id = p_profile and kind = 'points'), 0), 0)::bigint $$;

-- ========================= POINTS =========================
create or replace function public.adv_convert(p_points int) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_amount bigint;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if not (select points_on from public.adv_settings) then raise exception 'Les points sont en pause pour le moment'; end if;
  if p_points is null or p_points < 500 or p_points % 100 <> 0 then raise exception 'Convertissez au moins 500 points, par centaines'; end if;
  perform 1 from public.wallets where profile_id = v_uid for update;                -- une conversion à la fois par personne
  if p_points > public.adv_balance(v_uid) then raise exception 'Vous avez % point(s)', public.adv_balance(v_uid); end if;
  v_amount := p_points / 100 * public.adv_rate(public.adv_level((select points from public.adv_net(v_uid, now() - interval '12 months'))));
  if v_amount > public.adv_left() then raise exception 'Le budget du mois est atteint : vos points sont gardés, réessayez le mois prochain'; end if;
  perform public.adv_give(v_uid, 'points', v_amount, p_points || ' points convertis', p_points);
  return v_amount;
end;
$$;

-- ========================= PARRAINAGE =========================
-- Verse les deux bonus si le proche a assez dépensé. Sinon ne fait rien : on réessaie à la prochaine opération ou à l'ouverture de la page.
create or replace function public.adv_ref_pay(p_friend uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare r public.adv_referrals; s public.adv_settings; v_phone text;
begin
  select * into s from public.adv_settings;
  if not s.ref_on then return false; end if;
  select * into r from public.adv_referrals where friend_id = p_friend and paid_at is null for update;
  if not found or (select net_fcfa from public.adv_net(p_friend)) < s.ref_min_fcfa then return false; end if;
  if (select count(*) from public.profiles where id in (r.friend_id, r.sponsor_id) and status = 'actif') < 2 then return false; end if;
  -- Un téléphone par personne : un numéro absent ou partagé avec un autre compte ne donne pas de bonus.
  select right(regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g'), 10) into v_phone from public.profiles where id = p_friend;
  if length(v_phone) < 8 or exists (select 1 from public.profiles where id <> p_friend and right(regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g'), 10) = v_phone) then return false; end if;
  if s.ref_sponsor_fcfa + s.ref_friend_fcfa > public.adv_left() then return false; end if;
  if (select count(*) from public.adv_referrals where sponsor_id = r.sponsor_id and paid_at is not null and public.corp_month(paid_at) = public.corp_month(now())) >= s.ref_month_max then return false; end if;
  update public.adv_referrals set paid_at = now() where friend_id = p_friend;
  if s.ref_friend_fcfa > 0 then
    perform public.adv_give(r.friend_id, 'parrainage', s.ref_friend_fcfa, 'Bonus de bienvenue');
    perform public.notif_send(r.friend_id, 'parrainage', 'Votre bonus : ' || public.notif_fcfa(s.ref_friend_fcfa), 'Merci d''avoir rejoint Transvia avec un proche', '/avantages', true);
  end if;
  if s.ref_sponsor_fcfa > 0 then
    perform public.adv_give(r.sponsor_id, 'parrainage', s.ref_sponsor_fcfa, 'Parrainage de ' || split_part((select full_name from public.profiles where id = p_friend), ' ', 1));
    perform public.notif_send(r.sponsor_id, 'parrainage:' || p_friend, 'Bonus de parrainage : ' || public.notif_fcfa(s.ref_sponsor_fcfa), 'Votre proche utilise maintenant Transvia', '/avantages', true);
  end if;
  return true;
end;
$$;
create or replace function public.adv_link(p_friend uuid, p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare v_sponsor uuid; v_name text;
begin
  select c.profile_id, split_part(p.full_name, ' ', 1) into v_sponsor, v_name from public.adv_refcodes c join public.profiles p on p.id = c.profile_id and p.status = 'actif' and p.staff_role is null where c.code = upper(trim(coalesce(p_code, '')));
  if v_sponsor is null then raise exception 'Code de parrainage inconnu'; end if;
  if v_sponsor = p_friend then raise exception 'C''est votre propre code'; end if;
  insert into public.adv_referrals (friend_id, sponsor_id) values (p_friend, v_sponsor) on conflict do nothing;
  if not found then raise exception 'Vous avez déjà un parrain'; end if;
  return v_name;
end;
$$;
create or replace function public.adv_set_sponsor(p_code text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and created_at > now() - interval '30 days') or exists (select 1 from public.fin_ops where payer_id = auth.uid()) then
    raise exception 'Un parrain s''ajoute dans les 30 jours après l''inscription, avant le premier achat'; end if;
  return public.adv_link(auth.uid(), p_code);
end;
$$;
-- Inscription avec un code de parrainage. Un problème ici ne doit jamais empêcher une inscription.
create or replace function public.adv_on_signup() returns trigger
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  select raw_user_meta_data->>'ref' into v from auth.users where id = new.id;
  if v is not null then perform public.adv_link(new.id, v); end if;
  return null;
exception when others then return null;
end;
$$;
create trigger adv_signup after insert on public.profiles for each row execute function public.adv_on_signup();

-- ========================= CODES PROMO : ACHAT =========================
create or replace function public.adv_run(p_service text, a jsonb) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_service <> 'fret' then perform public.corp_run(p_service, a); return; end if;
  if coalesce((a->>'p_offers')::boolean, false) then raise exception 'Un code promo s''utilise avec le prix fixe, pas avec la comparaison d''offres'; end if;
  perform public.fret_create(a->>'p_origin', a->>'p_destination', a->>'p_pickup_address', a->>'p_delivery_address', (a->>'p_pickup_date')::date, (a->>'p_cargo')::fret_cargo_type, (a->>'p_truck_type')::fret_truck_type,
    a->>'p_description', (a->>'p_weight')::int, (a->>'p_volume')::numeric, a->>'p_recipient_name', a->>'p_recipient_phone', null, false);
end;
$$;
-- L'achat est d'abord essayé puis annulé pour connaître son prix exact (même méthode que le compte entreprise).
create or replace function public.adv_order(p_service text, p_args jsonb, p_code text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); c public.adv_codes; v_from bigint; v_total bigint; v_base bigint; v_real bigint; v_off bigint; v_bal bigint; v_id uuid; n int;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  select * into c from public.adv_codes where code = upper(replace(coalesce(p_code, ''), ' ', '')) for update;
  if c.id is null or c.status <> 'active' or public.pil_day(now()) < c.starts_on then raise exception 'Code promo inconnu'; end if;
  if public.pil_day(now()) > c.ends_on then raise exception 'Ce code promo est terminé'; end if;
  if not p_service = any (c.services) then raise exception 'Ce code promo ne marche pas pour ce service'; end if;
  if (select count(*) from public.adv_uses where code_id = c.id and profile_id = v_uid and discount_fcfa > returned_fcfa) >= c.per_person then raise exception 'Vous avez déjà utilisé ce code promo'; end if;
  if c.first_only and exists (select 1 from public.fin_ops where payer_id = v_uid and state <> 'annule') then raise exception 'Ce code promo est réservé au premier achat'; end if;
  begin
    perform public.wallet_post(v_uid, 1000000000, 'avantage', 'Calcul du prix', v_uid);
    select max(id) into v_from from public.wallet_entries where profile_id = v_uid;
    perform public.adv_run(p_service, p_args);
    select -sum(amount_fcfa) into v_total from public.wallet_entries where profile_id = v_uid and id > v_from and kind = 'paiement';
    select count(*), sum(o.paid) into n, v_base from public.fin_ops o where o.service = p_service and o.payer_id = v_uid and o.paid_at = now() and not exists (select 1 from public.adv_uses k where k.service = o.service and k.op_id = o.id);
    raise exception 'adv_essai' using errcode = 'TV002';
  exception when sqlstate 'TV002' then null;
  end;
  if n > 1 then raise exception 'Un code promo s''utilise pour un trajet à la fois'; end if;
  if coalesce(v_total, 0) <= 0 or coalesce(v_base, 0) <= 0 then raise exception 'Cet achat n''accepte pas de code promo'; end if;
  if v_base < c.min_fcfa then raise exception 'Ce code promo demande un achat d''au moins % FCFA', c.min_fcfa; end if;
  v_off := least(coalesce(c.amount_fcfa, v_base * c.percent / 100), c.max_fcfa, v_base);
  if v_off <= 0 then raise exception 'Cet achat est trop petit pour ce code promo'; end if;
  if v_off + coalesce((select sum(discount_fcfa - returned_fcfa) from public.adv_uses where code_id = c.id), 0) > c.budget_fcfa then raise exception 'Ce code promo est épuisé'; end if;
  select balance_fcfa into v_bal from public.wallets where profile_id = v_uid for update;
  if v_bal + v_off < v_total then raise exception 'Solde Wallet insuffisant : il faut % FCFA avec le code promo', v_total - v_off; end if;
  perform public.adv_give(v_uid, 'promo', v_off, 'Code promo ' || c.code);
  select max(id) into v_from from public.wallet_entries where profile_id = v_uid;
  perform public.adv_run(p_service, p_args);
  select -sum(amount_fcfa) into v_real from public.wallet_entries where profile_id = v_uid and id > v_from and kind = 'paiement';
  if v_real is distinct from v_total then raise exception 'Le prix vient de changer : recommencez'; end if;
  select o.id into strict v_id from public.fin_ops o where o.service = p_service and o.payer_id = v_uid and o.paid_at = now() and not exists (select 1 from public.adv_uses k where k.service = o.service and k.op_id = o.id);
  insert into public.adv_uses (service, op_id, code_id, profile_id, base_fcfa, discount_fcfa) values (p_service, v_id, c.id, v_uid, v_base, v_off);
  return jsonb_build_object('id', v_id, 'price', v_total, 'discount', v_off, 'paid', v_total - v_off);
end;
$$;

-- À la fin de la transaction qui termine ou rembourse une opération : la réduction est reprise pour la part remboursée, puis le parrainage est vérifié.
create or replace function public.adv_on_change() returns trigger
language plpgsql security definer set search_path = public as $$
declare u public.adv_uses; o record; v bigint; v_net bigint;
begin
  select * into u from public.adv_uses where service = tg_argv[0] and op_id = new.id for update;
  if u.op_id is null and not exists (select 1 from public.adv_referrals where paid_at is null) then return null; end if;
  select x.payer_id, x.state, x.paid - x.refunded as net into o from public.fin_ops x where x.service = tg_argv[0] and x.id = new.id;
  if o.payer_id is null then return null; end if;
  if u.op_id is not null then
    v_net := o.net;
    if tg_argv[0] = 'colis' then select total_fcfa - refunded_fcfa into v_net from public.colis_parcels where id = new.id; end if;      -- une indemnité n'est pas un remboursement du prix
    v := u.discount_fcfa - u.returned_fcfa - ceil(u.discount_fcfa * least(greatest(v_net, 0)::numeric / u.base_fcfa, 1))::bigint;
    v := least(v, (select balance_fcfa from public.wallets where profile_id = u.profile_id));
    if v > 0 then
      perform public.adv_give(u.profile_id, 'promo', -v, 'Réduction reprise, achat remboursé (' || (select code from public.adv_codes where id = u.code_id) || ')');
      update public.adv_uses set returned_fcfa = returned_fcfa + v where service = u.service and op_id = u.op_id;
    end if;
  end if;
  if o.state = 'termine' and exists (select 1 from public.adv_referrals where friend_id = o.payer_id and paid_at is null) then
    begin perform public.adv_ref_pay(o.payer_id); exception when others then null; end;          -- ne bloque jamais la fin d'un trajet
  end if;
  return null;
end;
$$;
create constraint trigger adv_change after update on public.carpool_bookings deferrable initially deferred for each row when (new.status <> old.status or new.refunded_fcfa <> old.refunded_fcfa) execute function public.adv_on_change('covoiturage');
create constraint trigger adv_change after update on public.bus_bookings deferrable initially deferred for each row when (new.status <> old.status or new.refunded_fcfa <> old.refunded_fcfa or new.total_fcfa <> old.total_fcfa or new.company_net_fcfa <> old.company_net_fcfa) execute function public.adv_on_change('autocar');
create constraint trigger adv_change after update on public.vtc_rides deferrable initially deferred for each row when (new.status <> old.status or new.refunded_fcfa <> old.refunded_fcfa) execute function public.adv_on_change('vtc');
create constraint trigger adv_change after update on public.colis_parcels deferrable initially deferred for each row when (new.status <> old.status or new.refunded_fcfa <> old.refunded_fcfa) execute function public.adv_on_change('colis');
create constraint trigger adv_change after update on public.fret_missions deferrable initially deferred for each row when (new.status <> old.status or new.refunded_fcfa <> old.refunded_fcfa or new.held <> old.held) execute function public.adv_on_change('fret');
create constraint trigger adv_change after update on public.rental_bookings deferrable initially deferred for each row when (new.status <> old.status) execute function public.adv_on_change('location');
create constraint trigger adv_change after update on public.tp_passes deferrable initially deferred for each row when (new.status <> old.status or new.settled <> old.settled) execute function public.adv_on_change('transports');

-- ========================= PAGE « MES AVANTAGES » =========================
create or replace function public.adv_my() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); p public.profiles; s public.adv_settings; v_code text; v_year bigint; r record;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  select * into p from public.profiles where id = v_uid; select * into s from public.adv_settings;
  select code into v_code from public.adv_refcodes where profile_id = v_uid;
  if v_code is null and p.staff_role is null and p.status = 'actif' then
    for i in 1..20 loop
      insert into public.adv_refcodes values (v_uid, coalesce(nullif(left(regexp_replace(upper(translate(split_part(p.full_name, ' ', 1), 'àâäéèêëîïôöùûüçÀÂÄÉÈÊËÎÏÔÖÙÛÜÇ', 'aaaeeeeiioouuucAAAEEEEIIOOUUUC')), '[^A-Z]', '', 'g'), 8), ''), 'AMI') || lpad((floor(random() * 100000))::int::text, 5, '0')) on conflict do nothing;
      select code into v_code from public.adv_refcodes where profile_id = v_uid;
      exit when v_code is not null;
    end loop;
  end if;
  for r in select friend_id from public.adv_referrals where v_uid in (friend_id, sponsor_id) and paid_at is null order by created_at limit 20 loop perform public.adv_ref_pay(r.friend_id); end loop;
  select points into v_year from public.adv_net(v_uid, now() - interval '12 months');
  return jsonb_build_object('points', public.adv_balance(v_uid), 'year_points', v_year, 'level', public.adv_level(v_year), 'rate', public.adv_rate(public.adv_level(v_year)), 'points_on', s.points_on, 'ref_on', s.ref_on,
    'ref_sponsor', s.ref_sponsor_fcfa, 'ref_friend', s.ref_friend_fcfa, 'ref_min', s.ref_min_fcfa, 'ref_month_max', s.ref_month_max, 'code', v_code, 'has_phone', length(regexp_replace(coalesce(p.phone, ''), '[^0-9]', '', 'g')) >= 8,
    'sponsor', (select split_part(x.full_name, ' ', 1) from public.adv_referrals f join public.profiles x on x.id = f.sponsor_id where f.friend_id = v_uid), 'sponsor_paid', (select f.paid_at is not null from public.adv_referrals f where f.friend_id = v_uid),
    'can_sponsor', p.created_at > now() - interval '30 days' and not exists (select 1 from public.adv_referrals where friend_id = v_uid) and not exists (select 1 from public.fin_ops where payer_id = v_uid),
    'friends', (select count(*) from public.adv_referrals where sponsor_id = v_uid), 'friends_paid', (select count(*) from public.adv_referrals where sponsor_id = v_uid and paid_at is not null),
    'moves', (select coalesce(jsonb_agg(jsonb_build_object('label', m.label, 'amount', m.amount_fcfa, 'at', m.created_at) order by m.id desc), '[]') from (select * from public.adv_moves where profile_id = v_uid order by id desc limit 20) m),
    'codes', (select coalesce(jsonb_agg(jsonb_build_object('code', c.code, 'name', c.name, 'percent', c.percent, 'amount', c.amount_fcfa, 'max', c.max_fcfa, 'min', c.min_fcfa, 'services', c.services, 'first_only', c.first_only, 'ends_on', c.ends_on) order by c.ends_on, c.code), '[]') from public.adv_codes c
      where c.listed and c.status = 'active' and public.pil_day(now()) between c.starts_on and c.ends_on and (select count(*) from public.adv_uses u where u.code_id = c.id and u.profile_id = v_uid and u.discount_fcfa > u.returned_fcfa) < c.per_person
        and coalesce((select sum(u.discount_fcfa - u.returned_fcfa) from public.adv_uses u where u.code_id = c.id), 0) < c.budget_fcfa and not (c.first_only and exists (select 1 from public.fin_ops o where o.payer_id = v_uid and o.state <> 'annule'))));
end;
$$;

-- ========================= ÉQUIPE =========================
create or replace function public.adv_code_save(p_id uuid, p_code text, p_name text, p_percent int, p_amount int, p_max int, p_min int, p_services text[], p_first boolean, p_person int, p_budget bigint, p_from date, p_to date, p_listed boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; v_code text := upper(replace(coalesce(p_code, ''), ' ', '')); v_max int := coalesce(p_amount, p_max);
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  if v_code !~ '^[A-Z0-9]{4,20}$' then raise exception 'Code : 4 à 20 lettres sans accent ou chiffres'; end if;
  if length(trim(coalesce(p_name, ''))) not between 3 and 80 then raise exception 'Nom de 3 à 80 caractères'; end if;
  if (p_percent is null) = (p_amount is null) then raise exception 'Choisissez un pourcentage ou un montant'; end if;
  if p_percent is not null and p_percent not between 1 and 50 then raise exception 'Réduction de 1 à 50 %%'; end if;
  if p_amount is not null and p_amount not between 100 and 100000 then raise exception 'Réduction de 100 à 100 000 FCFA'; end if;
  if v_max is null or v_max not between 100 and 100000 then raise exception 'Réduction maximum par achat : 100 à 100 000 FCFA'; end if;
  if coalesce(p_min, 0) not between 0 and 10000000 then raise exception 'Achat minimum invalide'; end if;
  if coalesce(cardinality(p_services), 0) = 0 or not p_services <@ array['covoiturage', 'autocar', 'vtc', 'colis', 'fret', 'location', 'transports'] then raise exception 'Choisissez au moins un service'; end if;
  if p_person is null or p_person not between 1 and 100 then raise exception 'De 1 à 100 utilisations par personne'; end if;
  if p_budget is null or p_budget < v_max or p_budget > 1000000000 then raise exception 'Le budget doit couvrir au moins une réduction (1 milliard FCFA au plus)'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to < public.pil_day(now()) or p_to - p_from > 366 then raise exception 'Dates invalides (un an au plus)'; end if;
  if exists (select 1 from public.adv_codes where code = v_code and id is distinct from p_id) then raise exception 'Ce code existe déjà'; end if;
  if p_id is null then
    insert into public.adv_codes (code, name, percent, amount_fcfa, max_fcfa, min_fcfa, services, first_only, per_person, budget_fcfa, starts_on, ends_on, listed, author_id)
    values (v_code, trim(p_name), p_percent, p_amount, v_max, coalesce(p_min, 0), p_services, coalesce(p_first, false), p_person, p_budget, p_from, p_to, coalesce(p_listed, false), auth.uid()) returning id into v_id;
  else
    update public.adv_codes set code = v_code, name = trim(p_name), percent = p_percent, amount_fcfa = p_amount, max_fcfa = v_max, min_fcfa = coalesce(p_min, 0), services = p_services, first_only = coalesce(p_first, false), per_person = p_person,
      budget_fcfa = p_budget, starts_on = p_from, ends_on = p_to, listed = coalesce(p_listed, false), status = 'brouillon' where id = p_id and status in ('brouillon', 'refusee');
    if not found then raise exception 'Ce code ne peut plus être modifié'; end if;
  end if;
  return v_id;
end;
$$;
create or replace function public.adv_code_submit(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v text; r record;
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  update public.adv_codes set status = 'a_valider', note = null where id = p_id and status = 'brouillon' returning code into v;
  if not found then raise exception 'Code introuvable ou déjà envoyé en validation'; end if;
  for r in select id from public.profiles where staff_role = 'fondateur' and status = 'actif' loop perform public.notif_send(r.id, 'code-a-valider:' || p_id, 'Code promo à valider', v, '/admin/avantages'); end loop;
end;
$$;
create or replace function public.adv_code_decide(p_id uuid, p_accept boolean, p_note text default null) returns void
language plpgsql security definer set search_path = public as $$
declare c public.adv_codes;
begin
  perform public.pil_check(array['fondateur']);
  select * into c from public.adv_codes where id = p_id for update;
  if c.id is null or c.status <> 'a_valider' then raise exception 'Code introuvable ou déjà traité'; end if;
  if not p_accept and coalesce(trim(p_note), '') = '' then raise exception 'Indiquez le motif du refus'; end if;
  update public.adv_codes set status = case when p_accept then 'active' else 'refusee' end, note = case when p_accept then null else left(trim(p_note), 200) end where id = p_id;
  perform public.notif_send(c.author_id, 'code-decision:' || p_id, case when p_accept then 'Code promo lancé' else 'Code promo refusé' end, c.code || coalesce('. ' || nullif(trim(p_note), ''), ''), '/admin/avantages');
  perform public.log_admin('code promo ' || c.code || case when p_accept then ' lancé, budget ' || c.budget_fcfa else ' refusé' end, null, p_note);
end;
$$;
create or replace function public.adv_code_stop(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  update public.adv_codes set status = 'terminee' where id = p_id and status = 'active' returning code into v;
  if not found then raise exception 'Ce code n''est pas en cours'; end if;
  perform public.log_admin('code promo ' || v || ' arrêté', null, null);
end;
$$;
create or replace function public.adv_code_list()
returns table (id uuid, code text, name text, percent int, amount_fcfa int, max_fcfa int, min_fcfa int, services text[], first_only boolean, per_person int, budget_fcfa bigint, starts_on date, ends_on date, listed boolean, status text, note text, author text, uses int, people int, spent_fcfa bigint, volume_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['croissance', 'fondateur']);
  return query select c.id, c.code, c.name, c.percent, c.amount_fcfa, c.max_fcfa, c.min_fcfa, c.services, c.first_only, c.per_person, c.budget_fcfa, c.starts_on, c.ends_on, c.listed, case when c.status = 'active' and c.ends_on < public.pil_day(now()) then 'terminee' else c.status end, c.note, p.full_name,
    x.n, x.k, x.s, x.v from public.adv_codes c join public.profiles p on p.id = c.author_id
  cross join lateral (select count(*)::int n, count(distinct u.profile_id)::int k, coalesce(sum(u.discount_fcfa - u.returned_fcfa), 0)::bigint s, coalesce(sum(u.base_fcfa), 0)::bigint v from public.adv_uses u where u.code_id = c.id and u.discount_fcfa > u.returned_fcfa) x
  order by array_position(array['a_valider', 'brouillon', 'refusee', 'active', 'terminee'], c.status), c.created_at desc limit 200;
end;
$$;
create or replace function public.adv_team() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['croissance', 'finance', 'fondateur']);
  return (select to_jsonb(s) from public.adv_settings s) || jsonb_build_object(
    'month', (select coalesce(jsonb_object_agg(k, a), '{}') from (select kind k, sum(amount_fcfa) a from public.adv_moves where public.corp_month(created_at) = public.corp_month(now()) group by kind) x), 'total', (select coalesce(sum(amount_fcfa), 0) from public.adv_moves),
    'referrals', (select count(*) from public.adv_referrals), 'referrals_paid', (select count(*) from public.adv_referrals where paid_at is not null));
end;
$$;
create or replace function public.adv_settings_save(p_points boolean, p_ref boolean, p_sponsor int, p_friend int, p_min int, p_max int, p_budget bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['fondateur']);
  if p_sponsor is null or p_friend is null or p_sponsor not between 0 and 10000 or p_friend not between 0 and 10000 then raise exception 'Bonus de 0 à 10 000 FCFA'; end if;
  if p_min is null or p_min not between 1000 and 1000000 then raise exception 'Achats demandés au proche : 1 000 à 1 000 000 FCFA'; end if;
  if p_max is null or p_max not between 1 and 1000 then raise exception 'De 1 à 1 000 bonus par mois et par parrain'; end if;
  if p_budget is null or p_budget not between 0 and 1000000000 then raise exception 'Budget de 0 à 1 milliard FCFA'; end if;
  update public.adv_settings set points_on = coalesce(p_points, false), ref_on = coalesce(p_ref, false), ref_sponsor_fcfa = p_sponsor, ref_friend_fcfa = p_friend, ref_min_fcfa = p_min, ref_month_max = p_max, monthly_budget_fcfa = p_budget where id;
  perform public.log_admin('réglages des avantages : parrain ' || p_sponsor || ', proche ' || p_friend || ', budget ' || p_budget, null, null);
end;
$$;

-- ========================= COMPTABILITÉ =========================
-- Contrôle : argent entré + versements de l'équipe + avantages offerts = Wallets + argent gardé + marge de Transvia. L'écart doit être 0.
drop function public.fin_overview();
create function public.fin_overview()
returns table (recharged_fcfa bigint, team_paid_fcfa bigint, wallets_fcfa bigint, held_fcfa bigint, margin_fcfa bigint, result_fcfa bigint, budget_fcfa bigint, insurance_fcfa bigint, gap_fcfa bigint, entries_gap_fcfa bigint, held jsonb, advantages_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
declare v_in bigint; v_team bigint; v_w bigint; v_h bigint; v_m bigint; v_e bigint; v_ins bigint; v_a bigint; v_j jsonb;
begin
  perform public.pil_check(array['finance', 'fondateur']);
  select coalesce(sum(amount_fcfa) filter (where kind = 'recharge_simulee'), 0), coalesce(sum(amount_fcfa), 0) into v_in, v_e from public.wallet_entries;
  select coalesce(-sum(amount_fcfa), 0) into v_team from public.fin_moves where kind = 'paiement';
  select coalesce(sum(amount_fcfa), 0) into v_a from public.adv_moves;
  select coalesce(sum(balance_fcfa), 0) into v_w from public.wallets;
  select coalesce(sum(x.h), 0), coalesce(sum(x.m), 0), coalesce(jsonb_agg(jsonb_build_object('service', x.service, 'held', x.h, 'orders', x.n, 'margin', x.m) order by x.h desc, x.service), '[]') into v_h, v_m, v_j
    from (select o.service, sum(o.held)::bigint h, sum(o.margin)::bigint m, count(*) filter (where o.held > 0) n from public.fin_ops o group by o.service) x;
  select coalesce(sum(p.insurance_fcfa), 0) into v_ins from public.colis_parcels p where p.status = 'livre';
  return query select v_in, v_team, v_w, v_h, v_m, v_m - v_team - v_a, public.fin_budget(), v_ins, v_in + v_team + v_a - v_w - v_h - v_m, v_w - v_e, v_j, v_a;
end;
$$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'adv\_%' or p.proname = 'fin_overview') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('adv_give', 'adv_left', 'adv_net', 'adv_level', 'adv_rate', 'adv_balance', 'adv_ref_pay', 'adv_link', 'adv_on_signup', 'adv_run', 'adv_on_change') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
