-- Lot 54 — Retours des testeurs : signaler un problème depuis n'importe quelle page, et pannes notées toutes seules.
alter table public.support_tickets drop constraint support_tickets_category_check;
alter table public.support_tickets add constraint support_tickets_category_check check (category in ('compte', 'paiement', 'reservation', 'securite', 'documents', 'autre', 'probleme')),
  add column level text check (level in ('bloque', 'genant', 'idee')), add column page text check (length(page) <= 200), add column device text check (length(device) <= 80), add column shot_path text;

create table public.app_errors (
  id bigint generated always as identity primary key,
  key text not null unique,                                    -- même panne sur la même page : une seule ligne, un compteur
  kind text not null check (kind in ('page', 'script', 'action', 'lecture')),
  page text not null,
  message text not null,
  device text,
  hits int not null default 1,
  people int not null default 0,
  last_by uuid,                                                -- compte concerné, pour pouvoir l'aider
  first_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  fixed_at timestamptz
);
create index app_errors_open_idx on public.app_errors (last_at desc) where fixed_at is null;

-- Retire ce qui pourrait désigner quelqu'un ou ouvrir quelque chose : identifiants, jetons, adresses, numéros, paramètres.
create or replace function public.err_clean(p text, p_max int) returns text
language sql immutable set search_path = public as $$
  select left(trim(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(coalesce(p, ''), '[?#][^\s"'')]*', '', 'g'), '[^\s@/]+@[^\s@/]+\.[^\s@/]+', '[email]', 'g'), '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F-]{22,27}', '[id]', 'g'), '\+?[0-9][0-9 .-]{7,}[0-9]', '[numéro]', 'g'), '[A-Za-z0-9_-]{24,}', '[jeton]', 'g')), p_max)
$$;
create or replace function public.err_report(p_kind text, p_page text, p_message text, p_device text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_page text := public.err_clean(p_page, 120); v_msg text := public.err_clean(p_message, 300); v_key text;
begin
  if p_kind is null or p_kind not in ('page', 'script', 'action', 'lecture') or v_page !~ '^/' or length(v_msg) < 3 then return; end if;
  v_key := encode(sha256(convert_to(p_kind || '|' || v_page || '|' || v_msg, 'UTF8')), 'hex');
  update public.app_errors set hits = hits + 1, last_at = now(), device = coalesce(left(p_device, 80), device), people = people + (auth.uid() is not null and last_by is distinct from auth.uid())::int, last_by = coalesce(auth.uid(), last_by), fixed_at = null where key = v_key;
  if found then return; end if;
  -- Frein : un robot ne doit pas pouvoir remplir la base.
  if (select count(*) from public.app_errors where first_at > now() - interval '1 hour') >= 100 then return; end if;
  insert into public.app_errors (key, kind, page, message, device, people, last_by) values (v_key, p_kind, v_page, v_msg, left(p_device, 80), (auth.uid() is not null)::int, auth.uid()) on conflict (key) do nothing;
  if p_kind in ('page', 'action') then perform public.notif_team('panne', 'Panne sur le site', v_page, '/admin/retours'); end if;
end;
$$;

create or replace function public.sup_bug(p_level text, p_message text, p_page text, p_device text default null, p_shot text default null, p_name text default null, p_contact text default null) returns text
language plpgsql security definer set search_path = public as $$
declare v_ref text;
begin
  if p_level is null or p_level not in ('bloque', 'genant', 'idee') then raise exception 'Dites-nous si vous êtes bloqué'; end if;
  if p_shot is not null and (auth.uid() is null or split_part(p_shot, '/', 1) <> auth.uid()::text or not exists (select 1 from storage.objects where bucket_id = 'documents' and name = p_shot)) then raise exception 'Capture introuvable : recommencez l''envoi'; end if;
  v_ref := public.sup_create('probleme', p_message, null, p_name, p_contact);
  update public.support_tickets set level = p_level, page = nullif(public.err_clean(p_page, 200), ''), device = left(nullif(trim(coalesce(p_device, '')), ''), 80), shot_path = p_shot where ref = v_ref;
  return v_ref;
end;
$$;
create or replace function public.sup_shot(p_ticket uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare t public.support_tickets;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into t from public.support_tickets where id = p_ticket and shot_path is not null;
  if not found or (t.profile_id is distinct from auth.uid() and not public.is_moderator()) then raise exception 'Capture introuvable'; end if;
  return t.shot_path;
end;
$$;

-- Pour l'équipe : pannes, et où en sont les vraies personnes inscrites.
create or replace function public.err_board() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'fondateur']);
  return jsonb_build_object(
    'errors', (select coalesce(jsonb_agg(to_jsonb(x) order by x.last_at desc), '[]') from (select e.id, e.kind, e.page, e.message, e.device, e.hits, e.people, e.first_at, e.last_at, e.last_by, p.full_name who from public.app_errors e left join public.profiles p on p.id = e.last_by where e.fixed_at is null order by e.last_at desc limit 60) x),
    'testers', (select coalesce(jsonb_agg(to_jsonb(x) order by x.since desc), '[]') from (select p.id, p.full_name who, p.phone, p.created_at since, u.last_sign_in_at seen, (select l.agent from public.sec_logins l where l.profile_id = p.id order by l.first_at desc limit 1) device,
        exists (select 1 from public.pay_orders o where o.profile_id = p.id and o.kind = 'recharge' and o.status = 'reussi') topped, (select count(*) from public.fin_ops f where f.payer_id = p.id) bought, exists (select 1 from public.partner_starts s where s.profile_id = p.id) or exists (select 1 from public.profile_roles r where r.profile_id = p.id) partner,
        (select count(*) from public.support_tickets t where t.profile_id = p.id and t.category = 'probleme') bugs
      from public.profiles p join auth.users u on u.id = p.id where u.email not like '%@essai.transvia.invalid' and p.staff_role is null order by p.created_at desc limit 100) x));
end;
$$;
create or replace function public.err_fix(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'fondateur']);
  update public.app_errors set fixed_at = now() where id = p_id and fixed_at is null;
  if not found then raise exception 'Déjà réglé'; end if;
end;
$$;

do $$
declare d text; n text; f record;
begin
  select pg_get_functiondef('public.sup_create(text, text, text, text, text)'::regprocedure) into d;
  n := replace(d, '''documents'', ''autre'')', '''documents'', ''autre'', ''probleme'')'); if n = d then raise exception 'Lot 54 : sup_create n''a pas été corrigée'; end if; execute n;
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('err_clean', 'err_report', 'err_board', 'err_fix', 'sup_bug', 'sup_shot') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname <> 'err_clean' then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.proname in ('err_report', 'sup_bug') then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
alter table public.app_errors enable row level security;
revoke all on public.app_errors from anon, authenticated;
