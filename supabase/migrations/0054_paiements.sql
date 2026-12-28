-- Lot 51 — Recharger et retirer par Mobile Money. Un faux opérateur sert aux essais ; le vrai se branchera sans changer ces règles.
-- Principe : la base décide seule de créditer. Elle appelle le site avec un ticket à usage unique ; le site interroge l'opérateur et rapporte sa réponse.
-- Ni la personne, ni l'adresse de retour, ni un message reçu d'internet ne peuvent déclarer un paiement réussi.

create table public.pay_config (one boolean primary key default true check (one), mode text not null default 'essai' check (mode in ('ferme', 'essai', 'reel')), changed_at timestamptz not null default now(), changed_by uuid references public.profiles(id));
insert into public.pay_config default values;
create table public.pay_tickets (hash text primary key, created_at timestamptz not null default now());
create table public.pay_orders (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique default 'TVP-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10)),
  profile_id uuid not null references public.profiles(id),
  kind text not null check (kind in ('recharge', 'retrait')),
  operator text not null check (operator in ('wave', 'orange', 'mtn')),
  amount_fcfa int not null check (amount_fcfa between 500 and 500000),
  phone text not null check (phone ~ '^\+225(01|05|07)[0-9]{8}$'),
  key uuid not null,                                          -- un double clic ne crée pas deux paiements
  live boolean not null,                                      -- faux : argent fictif du faux opérateur
  status text not null check (status in ('a_creer', 'attente', 'expire', 'a_valider', 'a_envoyer', 'envoi', 'reussi', 'echoue', 'annule', 'ecart')),
  url text check (url ~ '^(https://|/wallet/)'),
  provider_ref text,
  fee_fcfa int not null default 0 check (fee_fcfa >= 0),
  got_fcfa int,                                               -- montant annoncé par l'opérateur quand il diffère
  refunded boolean not null default false,
  reason text,
  fake_answer text check (fake_answer in ('accepte', 'refuse')),
  tries int not null default 0,
  taken_at timestamptz,
  next_check timestamptz not null default now(),
  created_at timestamptz not null default now(),
  done_at timestamptz,
  decided_by uuid references public.profiles(id),
  unique (profile_id, key)
);
create index pay_orders_profile_idx on public.pay_orders (profile_id, created_at desc);
create index pay_orders_open_idx on public.pay_orders (next_check) where status in ('a_creer', 'attente', 'expire', 'a_valider', 'a_envoyer', 'envoi', 'ecart');

-- ========================= RÉVEIL DU SITE =========================
create or replace function public.pay_ticket() returns text
language plpgsql security definer set search_path = public as $$
declare v text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin insert into public.pay_tickets (hash) values (encode(sha256(convert_to(v, 'UTF8')), 'hex')); return v; end;
$$;
create or replace function public.pay_ticket_use(p_ticket text) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from public.pay_tickets where hash = encode(sha256(convert_to(coalesce(p_ticket, ''), 'UTF8')), 'hex') and created_at > now() - interval '5 minutes';
  if not found then raise exception 'Accès refusé'; end if;
end;
$$;
create or replace function public.pay_wake() returns void
language plpgsql security definer set search_path = public as $$
begin
  if to_regnamespace('net') is null or coalesce(current_setting('transvia.pay', true), '') = txid_current()::text then return; end if;
  perform set_config('transvia.pay', txid_current()::text, true);
  execute 'select net.http_post(url := $1, body := $2, timeout_milliseconds := 25000)' using 'https://transvia-africa.vercel.app/api/paiements', jsonb_build_object('ticket', public.pay_ticket());
exception when others then raise warning 'paiement : %', sqlerrm;                 -- la relance de chaque minute prendra le relais
end;
$$;

-- ========================= ARGENT =========================
create or replace function public.pay_kind(p public.pay_orders) returns public.wallet_entry_kind
language sql immutable set search_path = public as $$ select (case when p.kind = 'recharge' then case when p.live then 'recharge' else 'recharge_simulee' end else case when p.live then 'retrait' else 'retrait_simule' end end)::public.wallet_entry_kind $$;
create or replace function public.pay_name(p text) returns text language sql immutable set search_path = public as $$ select case p when 'wave' then 'Wave' when 'orange' then 'Orange Money' else 'MTN MoMo' end $$;
create or replace function public.pay_team(p_title text, p_body text, p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin for r in select id from public.profiles where staff_role in ('finance', 'fondateur') and status = 'actif' loop perform public.notif_send(r.id, 'paiement-equipe:' || p_id, p_title, p_body, '/admin/paiements', true); end loop; end;
$$;
-- Rend l'argent d'un retrait qui n'est pas parti. Une seule fois : la ligne est verrouillée par l'appelant.
create or replace function public.pay_give_back(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare o public.pay_orders;
begin
  update public.pay_orders set refunded = true where id = p_id and kind = 'retrait' and not refunded returning * into o;
  if found then perform public.wallet_post(o.profile_id, o.amount_fcfa, public.pay_kind(o), 'Retrait rendu ' || o.ref, null); end if;
end;
$$;

-- Conditions communes. Plafonds : 200 000 FCFA par mois sans identité vérifiée, 2 000 000 avec.
create or replace function public.pay_open(p_operator text, p_amount int, p_phone text) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9+]', '', 'g'); v_mode text;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then raise exception 'Compte bloqué'; end if;
  select mode into v_mode from public.pay_config;
  if v_mode = 'ferme' then raise exception 'Les recharges et retraits sont fermés pour le moment'; end if;
  if coalesce(p_operator, '') not in ('wave', 'orange', 'mtn') then raise exception 'Choisissez Wave, Orange Money ou MTN'; end if;
  if p_amount is null or p_amount < 500 or p_amount > 500000 then raise exception 'Montant de 500 à 500 000 FCFA'; end if;
  v_phone := regexp_replace(v_phone, '^(\+225|00225|225)', '');
  if v_phone !~ '^(01|05|07)[0-9]{8}$' then raise exception 'Numéro ivoirien à 10 chiffres, qui commence par 01, 05 ou 07'; end if;
  return '+225' || v_phone;
end;
$$;

create or replace function public.pay_start(p_operator text, p_amount int, p_phone text, p_key uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_phone text := public.pay_open(p_operator, p_amount, p_phone); v_id uuid; v_month bigint; v_max int;
begin
  perform 1 from public.wallets where profile_id = auth.uid() for update;             -- une demande à la fois par personne
  select id into v_id from public.pay_orders where profile_id = auth.uid() and key = p_key;
  if found then return v_id; end if;
  if (select count(*) from public.pay_orders where profile_id = auth.uid() and kind = 'recharge' and status in ('a_creer', 'attente')) >= 3 then raise exception 'Trois recharges sont déjà en cours : terminez-les ou attendez 30 minutes'; end if;
  if (select count(*) from public.pay_orders where profile_id = auth.uid() and kind = 'recharge' and created_at > now() - interval '1 day') >= 20 then raise exception 'Vingt recharges par jour au plus'; end if;
  select coalesce(sum(amount_fcfa), 0) into v_month from public.pay_orders where profile_id = auth.uid() and kind = 'recharge' and status in ('a_creer', 'attente', 'reussi') and created_at >= date_trunc('month', now());
  v_max := case when (select id_verified from public.profiles where id = auth.uid()) then 2000000 else 200000 end;
  if v_month + p_amount > v_max then raise exception '%', case when v_max = 200000 then 'Plafond de 200 000 FCFA par mois : faites vérifier votre identité pour l''augmenter' else 'Plafond de 2 000 000 FCFA de recharges par mois' end; end if;
  insert into public.pay_orders (profile_id, kind, operator, amount_fcfa, phone, key, live, status) values (auth.uid(), 'recharge', p_operator, p_amount, v_phone, p_key, (select mode = 'reel' from public.pay_config), 'a_creer') returning id into v_id;
  perform public.pay_wake();
  return v_id;
end;
$$;

create or replace function public.pay_withdraw(p_operator text, p_amount int, p_phone text, p_key uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_phone text := public.pay_open(p_operator, p_amount, p_phone); v_id uuid; v_bal bigint; o public.pay_orders;
begin
  select balance_fcfa into v_bal from public.wallets where profile_id = auth.uid() for update;
  select id into v_id from public.pay_orders where profile_id = auth.uid() and key = p_key;
  if found then return v_id; end if;
  if not (select id_verified from public.profiles where id = auth.uid()) then raise exception 'Faites vérifier votre identité avant de retirer de l''argent'; end if;
  if not public.sec_pin_ok(auth.uid()) then raise exception 'Code PIN demandé : saisissez-le, puis recommencez'; end if;
  if p_amount < 1000 then raise exception 'Retrait de 1 000 FCFA au moins'; end if;
  if coalesce(v_bal, 0) < p_amount then raise exception 'Solde insuffisant'; end if;
  if (select coalesce(sum(amount_fcfa), 0) from public.pay_orders where profile_id = auth.uid() and kind = 'retrait' and not refunded and created_at > now() - interval '1 day') + p_amount > 1000000 then raise exception 'Un million de FCFA de retraits par jour au plus'; end if;
  insert into public.pay_orders (profile_id, kind, operator, amount_fcfa, phone, key, live, status) values (auth.uid(), 'retrait', p_operator, p_amount, v_phone, p_key, (select mode = 'reel' from public.pay_config), case when p_amount > 200000 then 'a_valider' else 'a_envoyer' end) returning * into o;
  -- L'argent quitte le Wallet tout de suite : il ne peut pas être dépensé deux fois.
  perform public.wallet_post(auth.uid(), -p_amount, public.pay_kind(o), 'Retrait ' || public.pay_name(p_operator) || ' ' || o.ref, auth.uid());
  -- Un voleur retirerait vers un numéro à lui : la personne est prévenue sur tous ses appareils.
  if not exists (select 1 from public.pay_orders where profile_id = auth.uid() and kind = 'retrait' and phone = v_phone and id <> o.id) then
    perform public.notif_send(auth.uid(), 'retrait-numero:' || o.id, 'Retrait vers un nouveau numéro', 'Si ce n''est pas vous, changez votre mot de passe et écrivez-nous', '/wallet/paiement/' || o.id, true);
  end if;
  if o.status = 'a_valider' then perform public.pay_team('Retrait à valider', o.ref || ' : ' || public.notif_fcfa(p_amount::bigint), o.id); else perform public.pay_wake(); end if;
  return o.id;
end;
$$;

create or replace function public.pay_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform 1 from public.pay_orders where id = p_id and profile_id = auth.uid() and kind = 'retrait' and status = 'a_valider' for update;
  if not found then raise exception 'Ce retrait ne peut plus être annulé'; end if;
  perform public.pay_give_back(p_id);
  update public.pay_orders set status = 'annule', done_at = now() where id = p_id;
end;
$$;

create or replace function public.pay_mine(p_id uuid default null) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc), '[]') from (select id, ref, kind, operator, case when kind = 'recharge' and status = 'reussi' then coalesce(got_fcfa, amount_fcfa) else amount_fcfa end amount_fcfa, right(phone, 10) phone, live, status, url, reason, created_at, done_at from public.pay_orders where profile_id = auth.uid() and (p_id is null or id = p_id) order by created_at desc limit 20) x
$$;
-- La page d'attente demande une vérification tout de suite, toutes les 5 secondes au plus.
create or replace function public.pay_refresh(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.pay_orders set next_check = now() where id = p_id and profile_id = auth.uid() and status in ('a_creer', 'attente', 'expire', 'a_envoyer', 'envoi') and (taken_at is null or taken_at < now() - interval '5 seconds') and created_at > now() - interval '2 days';
  if found then perform public.pay_wake(); end if;
end;
$$;
-- Faux opérateur : la personne joue la réponse de son téléphone. Impossible sur un vrai paiement.
create or replace function public.pay_fake_answer(p_id uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.pay_orders set fake_answer = case when p_ok then 'accepte' else 'refuse' end, next_check = now(), taken_at = null where id = p_id and profile_id = auth.uid() and not live and kind = 'recharge' and status in ('attente', 'expire') and fake_answer is null;
  if not found then raise exception 'Ce paiement d''essai n''attend plus de réponse'; end if;
  perform public.pay_wake();
end;
$$;

-- ========================= APPELÉES PAR LE SITE AVEC UN TICKET =========================
create or replace function public.pay_take(p_ticket text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  perform public.pay_ticket_use(p_ticket);
  with due as (
    select id from public.pay_orders where next_check <= now()
      and ((status = 'a_creer' and (taken_at is null or taken_at < now() - interval '1 minute')) or (status in ('attente', 'expire') and created_at > now() - interval '2 days') or status in ('a_envoyer', 'envoi'))
      order by next_check limit 40 for update skip locked
  ), took as (
    -- Un retrait passe à « envoi » avant de partir : si le site s'arrête là, on demande à l'opérateur, on ne renvoie jamais à l'aveugle.
    update public.pay_orders o set taken_at = now(), tries = o.tries + (o.status in ('a_creer', 'a_envoyer'))::int, status = case when o.status = 'a_envoyer' then 'envoi' else o.status end,
      next_check = now() + case when o.created_at > now() - interval '10 minutes' then interval '15 seconds' when o.created_at > now() - interval '2 hours' then interval '1 minute' else interval '10 minutes' end
      from due, public.pay_orders old where o.id = due.id and old.id = o.id
      returning o.*, case old.status when 'a_creer' then 'creer' when 'a_envoyer' then 'verser' when 'envoi' then 'verifier_versement' else 'verifier' end as job
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'job', job, 'ref', ref, 'operator', operator, 'amount', amount_fcfa, 'phone', phone, 'live', live, 'provider_ref', provider_ref,
    'fake', case when live then null when kind = 'recharge' then fake_answer when phone like '%0000' then 'refuse' else 'accepte' end)), '[]') into v from took;
  return jsonb_build_object('ticket', public.pay_ticket(), 'jobs', v);
end;
$$;

-- Une réponse de l'opérateur : { id, state: cree | attente | envoye | reussi | echoue | absent, amount, fee, url, provider_ref, reason }
create or replace function public.pay_apply(r jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare o public.pay_orders; v text := r->>'state'; v_got int := (r->>'amount')::int; v_why text := left(nullif(trim(coalesce(r->>'reason', '')), ''), 200);
begin
  select * into o from public.pay_orders where id = (r->>'id')::uuid for update;
  if not found or o.status in ('reussi', 'ecart', 'a_valider') then return; end if;
  if r->>'provider_ref' is not null then update public.pay_orders set provider_ref = left(r->>'provider_ref', 100) where id = o.id; end if;
  if v = 'reussi' and v_got is distinct from o.amount_fcfa then
    update public.pay_orders set status = 'ecart', got_fcfa = v_got, reason = 'Montant annoncé par l''opérateur : ' || coalesce(v_got::text, 'aucun') where id = o.id;
    perform public.pay_team('Paiement à regarder', o.ref || ' : le montant ne correspond pas', o.id); return;
  end if;
  if o.kind = 'recharge' then
    if v = 'cree' and o.status = 'a_creer' then update public.pay_orders set status = 'attente', url = r->>'url', next_check = now() + interval '10 seconds' where id = o.id;
    -- Un paiement confirmé en retard, même après un refus ou une expiration, est crédité : la personne a bien payé.
    elsif v = 'reussi' then
      update public.pay_orders set status = 'reussi', done_at = now(), reason = null, fee_fcfa = greatest(coalesce((r->>'fee')::int, 0), 0) where id = o.id;
      perform public.wallet_post(o.profile_id, o.amount_fcfa, public.pay_kind(o), 'Recharge ' || public.pay_name(o.operator) || ' ' || o.ref, null);
      perform public.notif_send(o.profile_id, 'paiement:' || o.id, 'Recharge reçue', public.notif_fcfa(o.amount_fcfa::bigint) || ' ajoutés à votre Wallet', '/wallet/paiement/' || o.id, true);
    elsif v = 'echoue' and o.status in ('a_creer', 'attente', 'expire') then update public.pay_orders set status = 'echoue', done_at = now(), reason = coalesce(v_why, 'Paiement refusé') where id = o.id;
    end if;
  elsif o.status in ('envoi', 'a_envoyer') then
    if v = 'reussi' then
      update public.pay_orders set status = 'reussi', done_at = now(), fee_fcfa = greatest(coalesce((r->>'fee')::int, 0), 0) where id = o.id;
      perform public.notif_send(o.profile_id, 'paiement:' || o.id, 'Retrait envoyé', public.notif_fcfa(o.amount_fcfa::bigint) || ' vers ' || right(o.phone, 10), '/wallet/paiement/' || o.id, true);
    elsif v = 'echoue' then
      perform public.pay_give_back(o.id);
      update public.pay_orders set status = 'echoue', done_at = now(), reason = coalesce(v_why, 'Refusé par l''opérateur') where id = o.id;
      perform public.notif_send(o.profile_id, 'paiement:' || o.id, 'Retrait refusé', 'L''argent est de retour sur votre Wallet. ' || coalesce(v_why, 'Vérifiez le numéro'), '/wallet/paiement/' || o.id, true);
    -- L'opérateur ne connaît pas ce versement : on ne le renvoie qu'après 2 minutes, trois fois au plus.
    elsif v = 'absent' and o.status = 'envoi' and o.created_at < now() - interval '2 minutes' then
      if o.tries < 3 then update public.pay_orders set status = 'a_envoyer', next_check = now() + interval '1 minute' where id = o.id;
      else update public.pay_orders set status = 'ecart', reason = 'L''opérateur ne trouve pas ce versement après trois envois' where id = o.id; perform public.pay_team('Paiement à regarder', o.ref || ' : versement introuvable chez l''opérateur', o.id); end if;
    end if;
  elsif v = 'reussi' then                                                             -- déjà rendu à la personne, mais l'opérateur dit l'avoir payé
    update public.pay_orders set status = 'ecart', reason = 'Payé par l''opérateur après avoir été rendu sur le Wallet' where id = o.id;
    perform public.pay_team('Paiement à regarder', o.ref || ' : payé et rendu à la fois', o.id);
  end if;
end;
$$;
create or replace function public.pay_done(p_ticket text, p_results jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  perform public.pay_ticket_use(p_ticket);
  for r in select x from jsonb_array_elements(coalesce(p_results, '[]')) x limit 100 loop
    begin perform public.pay_apply(r); n := n + 1; exception when others then raise warning 'paiement % : %', r->>'id', sqlerrm; end;                     -- un paiement en erreur n'arrête pas les autres
  end loop;
  return n;
end;
$$;

-- Chaque minute.
create or replace function public.pay_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from public.pay_tickets where created_at < now() - interval '10 minutes';
  update public.pay_orders set status = 'expire' where status = 'attente' and created_at < now() - interval '30 minutes';
  update public.pay_orders set status = 'echoue', done_at = now(), reason = 'Opérateur injoignable : rien n''a été pris' where status = 'a_creer' and created_at < now() - interval '30 minutes';
  select count(*) into n from public.pay_orders where next_check <= now() and (status in ('a_creer', 'attente', 'a_envoyer', 'envoi') or (status = 'expire' and created_at > now() - interval '2 days'));
  if n > 0 then perform public.pay_wake(); end if;
  return n;
end;
$$;
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then execute $c$select cron.schedule('transvia-paiements', '* * * * *', 'select public.pay_sweep()')$c$; end if;
end $$;

-- ========================= FINANCE =========================
create or replace function public.pay_board() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['finance', 'fondateur']);
  return (select jsonb_build_object('mode', (select mode from public.pay_config),
    'rows', (select coalesce(jsonb_agg(to_jsonb(x) order by x.urgent desc, x.created_at desc), '[]') from (
      select o.id, o.ref, o.kind, o.operator, o.amount_fcfa, o.got_fcfa, o.fee_fcfa, o.phone, o.live, o.status, o.reason, o.refunded, o.provider_ref, o.created_at, o.done_at, p.full_name who, u.email::text email, o.profile_id = auth.uid() mine,
        (o.status in ('a_valider', 'ecart') or (o.status in ('a_envoyer', 'envoi') and o.created_at < now() - interval '1 hour')) urgent
      from public.pay_orders o join public.profiles p on p.id = o.profile_id join auth.users u on u.id = o.profile_id order by urgent desc, o.created_at desc limit 100) x),
    'totals', (select coalesce(jsonb_agg(to_jsonb(t) order by t.operator, t.kind), '[]') from (
      select operator, kind, live, count(*) n, sum(case when kind = 'recharge' then coalesce(got_fcfa, amount_fcfa) else amount_fcfa end)::bigint amount, sum(fee_fcfa)::bigint fee from public.pay_orders where status = 'reussi' and done_at > now() - interval '30 days' group by 1, 2, 3) t)));
end;
$$;
-- Retrait à valider, ou écart à trancher. p_ok : pour un écart, « l'opérateur a bien l'argent » (recharge) ou « l'argent est bien parti » (retrait).
create or replace function public.pay_decide(p_id uuid, p_ok boolean, p_note text) returns void
language plpgsql security definer set search_path = public as $$
declare o public.pay_orders; v_note text := left(trim(coalesce(p_note, '')), 200);
begin
  perform public.pil_check(array['finance', 'fondateur']);
  select * into o from public.pay_orders where id = p_id and status in ('a_valider', 'ecart') for update;
  if not found then raise exception 'Déjà traité'; end if;
  if o.profile_id = auth.uid() then raise exception 'C''est votre propre paiement : une autre personne de la Finance doit décider'; end if;
  if (not p_ok or o.status = 'ecart') and length(v_note) < 5 then raise exception 'Expliquez votre décision'; end if;
  if o.status = 'a_valider' then
    if p_ok then update public.pay_orders set status = 'a_envoyer', next_check = now(), decided_by = auth.uid() where id = p_id; perform public.pay_wake();
    else perform public.pay_give_back(p_id); update public.pay_orders set status = 'echoue', reason = v_note, done_at = now(), decided_by = auth.uid() where id = p_id;
      perform public.notif_send(o.profile_id, 'paiement:' || o.id, 'Retrait refusé', 'L''argent est de retour sur votre Wallet. ' || v_note, '/wallet/paiement/' || o.id); end if;
  elsif o.kind = 'recharge' then
    if p_ok then
      if coalesce(o.got_fcfa, 0) <= 0 then raise exception 'L''opérateur n''a annoncé aucun montant'; end if;
      perform public.wallet_post(o.profile_id, o.got_fcfa, public.pay_kind(o), 'Recharge ' || public.pay_name(o.operator) || ' ' || o.ref, auth.uid());
      perform public.notif_send(o.profile_id, 'paiement:' || o.id, 'Recharge reçue', public.notif_fcfa(o.got_fcfa::bigint) || ' ajoutés à votre Wallet', '/wallet/paiement/' || o.id);
    end if;
    update public.pay_orders set status = case when p_ok then 'reussi' else 'echoue' end, reason = v_note, done_at = now(), decided_by = auth.uid() where id = p_id;
  else
    if p_ok and o.refunded then
      if (select balance_fcfa from public.wallets where profile_id = o.profile_id for update) < o.amount_fcfa then raise exception 'Solde insuffisant pour reprendre cet argent : contactez la personne'; end if;
      perform public.wallet_post(o.profile_id, -o.amount_fcfa, public.pay_kind(o), 'Retrait ' || public.pay_name(o.operator) || ' ' || o.ref, auth.uid());
      update public.pay_orders set refunded = false where id = p_id;
    elsif not p_ok then perform public.pay_give_back(p_id); end if;
    update public.pay_orders set status = case when p_ok then 'reussi' else 'echoue' end, reason = v_note, done_at = now(), decided_by = auth.uid() where id = p_id;
  end if;
  perform public.log_admin('paiement ' || o.ref, o.profile_id, case when p_ok then 'accepté' else 'refusé' end || case when v_note <> '' then ' : ' || v_note else '' end);
end;
$$;
create or replace function public.pay_mode_set(p_mode text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['fondateur']);
  if p_mode = 'reel' then raise exception 'Aucun vrai opérateur n''est encore branché'; end if;
  if coalesce(p_mode, '') not in ('ferme', 'essai') then raise exception 'Choix invalide'; end if;
  update public.pay_config set mode = p_mode, changed_at = now(), changed_by = auth.uid();
  perform public.log_admin('paiements', null, case p_mode when 'ferme' then 'fermés' else 'ouverts en essai' end);
end;
$$;
-- De l'argent fictif ne doit jamais pouvoir sortir en vrai : le passage au réel est impossible tant qu'il en reste une trace.
create or replace function public.pay_real_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.mode = 'reel' and old.mode <> 'reel' and (exists (select 1 from public.wallet_entries where kind in ('recharge_simulee', 'retrait_simule')) or exists (select 1 from public.pay_orders where not live)) then raise exception 'Il reste de l''argent fictif : effacez d''abord les données d''essai'; end if;
  if new.mode = 'essai' and old.mode = 'reel' then raise exception 'Le site utilise de vrais paiements : le mode essai est interdit'; end if;
  return new;
end;
$$;
create trigger pay_real_guard before update on public.pay_config for each row execute function public.pay_real_guard();

drop function public.fin_overview();
create function public.fin_overview()
returns table (recharged_fcfa bigint, team_paid_fcfa bigint, wallets_fcfa bigint, held_fcfa bigint, margin_fcfa bigint, result_fcfa bigint, budget_fcfa bigint, insurance_fcfa bigint, gap_fcfa bigint, entries_gap_fcfa bigint, held jsonb, advantages_fcfa bigint, credit_fcfa bigint, cash_fcfa bigint, withdrawn_fcfa bigint, fees_fcfa bigint, leaving_fcfa bigint)
language plpgsql stable security definer set search_path = public as $$
declare v_in bigint; v_out bigint; v_f bigint; v_l bigint; v_team bigint; v_w bigint; v_h bigint; v_m bigint; v_e bigint; v_ins bigint; v_a bigint; v_c bigint; v_cash bigint; v_j jsonb;
begin
  perform public.pil_check(array['finance', 'fondateur']);
  select coalesce(sum(amount_fcfa) filter (where kind in ('recharge_simulee', 'recharge')), 0), coalesce(-sum(amount_fcfa) filter (where kind in ('retrait_simule', 'retrait')), 0), coalesce(sum(amount_fcfa), 0) into v_in, v_out, v_e from public.wallet_entries;
  select coalesce(sum(fee_fcfa), 0), coalesce(sum(amount_fcfa) filter (where kind = 'retrait' and not refunded and status in ('a_valider', 'a_envoyer', 'envoi', 'ecart')), 0) into v_f, v_l from public.pay_orders;
  select coalesce(-sum(amount_fcfa), 0) into v_team from public.fin_moves where kind = 'paiement';
  select coalesce(sum(amount_fcfa), 0) into v_a from public.adv_moves;
  select coalesce(sum(amount_fcfa), 0) into v_c from public.corp_credit_moves;
  select coalesce(sum(b.cash_fcfa), 0) into v_cash from public.bus_bookings b;
  select coalesce(sum(balance_fcfa), 0) into v_w from public.wallets;
  select coalesce(sum(x.h), 0), coalesce(sum(x.m), 0), coalesce(jsonb_agg(jsonb_build_object('service', x.service, 'held', x.h, 'orders', x.n, 'margin', x.m) order by x.h desc, x.service), '[]') into v_h, v_m, v_j
    from (select o.service, sum(o.held)::bigint h, sum(o.margin)::bigint m, count(*) filter (where o.held > 0) n from public.fin_ops o group by o.service) x;
  select coalesce(sum(p.insurance_fcfa), 0) into v_ins from public.colis_parcels p where p.status = 'livre';
  return query select v_in, v_team, v_w, v_h, v_m, v_m - v_team - v_a - v_f, public.fin_budget(), v_ins, v_in - v_out + v_team + v_a + v_c - v_w - v_h - v_m, v_w - v_e, v_j, v_a, v_c, v_cash, v_out, v_f, v_l;
end;
$$;
revoke all on function public.fin_overview() from public, anon;
grant execute on function public.fin_overview() to authenticated;

-- Fonctions des lots précédents, corrigées sans être réécrites.
do $$
declare x record; d text; n text;
begin
  for x in select * from (values
    ('pil_alerts', 'e.kind = ''recharge_simulee''', 'e.kind in (''recharge_simulee'', ''recharge'')'),
    ('launch_state', 'has_function_privilege(''authenticated'', ''public.wallet_topup_simulated(bigint)'', ''execute'')', '(select mode <> ''reel'' from public.pay_config)'),
    ('backup_skip', '''push_tickets''', '''push_tickets'', ''pay_tickets''')
  ) v(f, a, b) loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = x.f;
    n := replace(d, x.a, x.b);
    if n = d then raise exception 'Lot 51 : % n''a pas été corrigée', x.f; end if;
    execute n;
  end loop;
end $$;
-- L'ancienne recharge créditait sans rien demander.
revoke execute on function public.wallet_topup_simulated(bigint) from authenticated;

-- ========================= DROITS =========================
alter table public.pay_config enable row level security; alter table public.pay_tickets enable row level security; alter table public.pay_orders enable row level security;
revoke all on public.pay_config, public.pay_tickets, public.pay_orders from anon, authenticated;
create or replace function public.pay_mode() returns text language sql stable security definer set search_path = public as $$ select mode from public.pay_config $$;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'pay\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('pay_mode', 'pay_start', 'pay_withdraw', 'pay_cancel', 'pay_mine', 'pay_refresh', 'pay_fake_answer', 'pay_board', 'pay_decide', 'pay_mode_set') then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.proname in ('pay_take', 'pay_done') then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
