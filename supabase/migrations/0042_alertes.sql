-- Lot 37 — Alertes sur l'appareil, même quand Transvia est fermé (Web Push).
-- Chaque notification déjà écrite par le site part aussi vers les appareils où la personne a dit oui.
-- La base réveille le site avec un ticket à usage unique ; le site prend les alertes en attente, les chiffre et les envoie.
-- Un appareil ne reçoit plus rien dès que sa connexion est fermée (déconnexion, appareil retiré à distance).

create table public.push_devices (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  session_id uuid not null,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  lang text not null default 'fr' check (lang in ('fr', 'en', 'es', 'pt', 'ar', 'zh', 'ru')),
  created_at timestamptz not null default now(),
  last_ok_at timestamptz
);
create index push_devices_profile_idx on public.push_devices (profile_id);
create table public.push_prefs (profile_id uuid primary key references public.profiles(id) on delete cascade, night_quiet boolean not null default true);
create table public.push_jobs (
  id bigint generated always as identity primary key,
  device_id uuid not null references public.push_devices(id) on delete cascade,
  notification_id bigint not null references public.notifications(id) on delete cascade,
  not_before timestamptz not null default now(),
  taken_at timestamptz,
  tries int not null default 0,
  created_at timestamptz not null default now()
);
create index push_jobs_device_idx on public.push_jobs (device_id);
create index push_jobs_notification_idx on public.push_jobs (notification_id);
create index push_jobs_due_idx on public.push_jobs (not_before);
-- Clés d'envoi : créées par le site au premier réveil, jamais lisibles par un utilisateur, l'équipe comprise.
create table public.push_keys (one boolean primary key default true check (one), public_key text not null, private_key text not null, created_at timestamptz not null default now());
create table public.push_tickets (hash text primary key, created_at timestamptz not null default now());

-- ---------- Réveil du site ----------
create or replace function public.push_ticket() returns text
language plpgsql security definer set search_path = public as $$
declare v text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  insert into public.push_tickets (hash) values (encode(sha256(convert_to(v, 'UTF8')), 'hex'));
  return v;
end;
$$;
create or replace function public.push_ticket_use(p_ticket text) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from public.push_tickets where hash = encode(sha256(convert_to(coalesce(p_ticket, ''), 'UTF8')), 'hex') and created_at > now() - interval '5 minutes';
  if not found then raise exception 'Accès refusé'; end if;
end;
$$;
create or replace function public.push_wake() returns void
language plpgsql security definer set search_path = public as $$
begin
  if to_regnamespace('net') is null then return; end if;
  execute 'select net.http_post(url := $1, body := $2, timeout_milliseconds := 15000)'
    using 'https://transvia-africa.vercel.app/api/alertes', jsonb_build_object('ticket', public.push_ticket());
end;
$$;

-- Ce qui peut attendre 7 h du matin (heure d'Abidjan). Courses, billets, colis, messages, sécurité : jamais retardés.
create or replace function public.push_not_before(p_topic text, p_link text, p_quiet boolean) returns timestamptz
language sql stable set search_path = public as $$
  select case when p_quiet and (h >= 22 or h < 7)
      and (p_topic ~ '^(campagne|code-|offres:|document|role|identite|idee|aide|factur|entretien|parrainage|versement|note-|reponse-|service|equipe|fonction|valider|photo-|ligne|femmes|reclamation|membre|entreprise)' or p_link ~ '^/(fret|location)')
    then ((date_trunc('day', l) + case when h >= 22 then interval '1 day' else interval '0' end + interval '7 hours') at time zone 'Africa/Abidjan') else now() end
  from (select now() at time zone 'Africa/Abidjan' as l, extract(hour from now() at time zone 'Africa/Abidjan') as h) x
$$;

create or replace function public.push_on_notification() returns trigger
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  begin
    insert into public.push_jobs (device_id, notification_id, not_before)
      select d.id, x.id, public.push_not_before(x.topic, x.link, coalesce(p.night_quiet, true))
      from fresh x join public.push_devices d on d.profile_id = x.profile_id
        join auth.sessions s on s.id = d.session_id and s.user_id = d.profile_id and (s.not_after is null or s.not_after > now())
        left join public.push_prefs p on p.profile_id = x.profile_id
      where x.read_at is null;
    get diagnostics n = row_count;
    -- Un seul réveil par opération, même quand elle prévient beaucoup de monde.
    if n > 0 and coalesce(current_setting('transvia.push', true), '') <> txid_current()::text then
      perform set_config('transvia.push', txid_current()::text, true);
      perform public.push_wake();
    end if;
  exception when others then raise warning 'alerte : %', sqlerrm;                -- une alerte en échec ne bloque jamais une opération
  end;
  return null;
end;
$$;
create trigger push_after_insert after insert on public.notifications referencing new table as fresh for each statement execute function public.push_on_notification();

-- Chaque minute : relance ce qui n'est pas parti, envoie ce qui attendait le matin, fait le ménage.
create or replace function public.push_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  delete from public.push_tickets where created_at < now() - interval '10 minutes';
  delete from public.push_jobs j using public.notifications x where x.id = j.notification_id and (x.read_at is not null or j.not_before < now() - interval '1 day' or (j.tries >= 3 and j.taken_at < now() - interval '2 minutes'));
  delete from public.push_devices d where not exists (select 1 from auth.sessions s where s.id = d.session_id and s.user_id = d.profile_id and (s.not_after is null or s.not_after > now()));
  select count(*) into n from public.push_jobs where not_before <= now() and (taken_at is null or taken_at < now() - interval '2 minutes');
  if n > 0 or not exists (select 1 from public.push_keys) then perform public.push_wake(); end if;
  return n;
end;
$$;

-- ---------- Appelées par le site avec un ticket ----------
create or replace function public.push_take(p_ticket text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_jobs jsonb; k public.push_keys;
begin
  perform public.push_ticket_use(p_ticket);
  select * into k from public.push_keys;
  if not found then return jsonb_build_object('ticket', public.push_ticket(), 'keys', null, 'jobs', '[]'::jsonb); end if;
  with due as (
    select j.id from public.push_jobs j where j.not_before <= now() and j.tries < 3 and (j.taken_at is null or j.taken_at < now() - interval '2 minutes') order by j.id limit 200 for update skip locked
  ), took as (
    update public.push_jobs j set taken_at = now(), tries = tries + 1 from due where j.id = due.id returning j.*
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'endpoint', d.endpoint, 'p256dh', d.p256dh, 'auth', d.auth, 'lang', d.lang, 'note', x.id, 'topic', x.topic, 'title', x.title, 'body', x.body,
      'ttl', case when x.topic ~ '^(offre-vtc|vtc):' then 900 else 86400 end, 'unread', (select count(*) from public.notifications u where u.profile_id = x.profile_id and u.read_at is null)) order by t.id), '[]') into v_jobs
    from took t join public.push_devices d on d.id = t.device_id join public.notifications x on x.id = t.notification_id and x.read_at is null
      join auth.sessions s on s.id = d.session_id and s.user_id = d.profile_id and (s.not_after is null or s.not_after > now());
  return jsonb_build_object('ticket', public.push_ticket(), 'keys', jsonb_build_object('public', k.public_key, 'private', k.private_key), 'jobs', v_jobs);
end;
$$;
create or replace function public.push_setup(p_ticket text, p_public text, p_private text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.push_ticket_use(p_ticket);
  if p_public !~ '^[A-Za-z0-9_-]{87}$' or p_private !~ '^[A-Za-z0-9_-]{43}$' then raise exception 'Clés invalides'; end if;
  insert into public.push_keys (public_key, private_key) values (p_public, p_private) on conflict do nothing;
end;
$$;
-- p_done : envoyées ; p_gone : l'appareil n'existe plus. Le reste sera réessayé, trois fois au plus.
create or replace function public.push_done(p_ticket text, p_done bigint[], p_gone bigint[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.push_ticket_use(p_ticket);
  update public.push_devices set last_ok_at = now() where id in (select device_id from public.push_jobs where id = any(p_done));
  delete from public.push_devices where id in (select device_id from public.push_jobs where id = any(p_gone) and taken_at is not null);
  delete from public.push_jobs where id = any(p_done);
  if exists (select 1 from public.push_jobs where not_before <= now() and taken_at is null) then perform public.push_wake(); end if;
end;
$$;

-- ---------- Appelées par la personne ----------
create or replace function public.push_state() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('key', (select public_key from public.push_keys), 'night_quiet', coalesce((select night_quiet from public.push_prefs where profile_id = auth.uid()), true),
    'devices', (select count(*) from public.push_devices d join auth.sessions s on s.id = d.session_id and s.user_id = d.profile_id where d.profile_id = auth.uid()))
  where auth.uid() is not null
$$;
create or replace function public.push_save(p_endpoint text, p_p256dh text, p_auth text, p_lang text) returns void
language plpgsql security definer set search_path = public as $$
declare v_session uuid := public.sec_session_id();
begin
  if auth.uid() is null or v_session is null or not exists (select 1 from auth.sessions where id = v_session and user_id = auth.uid()) then raise exception 'Connexion requise'; end if;
  -- Seulement les services d'alerte des navigateurs connus : le site n'écrit jamais à une autre adresse.
  if length(coalesce(p_endpoint, '')) > 1000 or coalesce(p_endpoint, '') !~ '^https://(fcm\.googleapis\.com|jmt17\.google\.com|updates\.push\.services\.mozilla\.com|[a-z0-9-]+\.push\.apple\.com|[a-z0-9-]+(\.[a-z0-9-]+)*\.notify\.windows\.com)/[!-~]+$'
    or coalesce(p_p256dh, '') !~ '^[A-Za-z0-9_-]{87}$' or coalesce(p_auth, '') !~ '^[A-Za-z0-9_-]{22}$' then raise exception 'Cet appareil ne permet pas les alertes'; end if;
  insert into public.push_devices (profile_id, session_id, endpoint, p256dh, auth, lang) values (auth.uid(), v_session, p_endpoint, p_p256dh, p_auth, case when p_lang in ('en', 'es', 'pt', 'ar', 'zh', 'ru') then p_lang else 'fr' end)
    on conflict (endpoint) do update set profile_id = excluded.profile_id, session_id = excluded.session_id, p256dh = excluded.p256dh, auth = excluded.auth, lang = excluded.lang;
  -- Appareil passé à un autre compte : rien de l'ancien compte n'y part.
  delete from public.push_jobs j using public.push_devices d, public.notifications x where d.id = j.device_id and x.id = j.notification_id and d.endpoint = p_endpoint and x.profile_id <> d.profile_id;
  delete from public.push_devices where profile_id = auth.uid() and id not in (select id from public.push_devices where profile_id = auth.uid() order by (endpoint = p_endpoint) desc, coalesce(last_ok_at, created_at) desc limit 10);
end;
$$;
create or replace function public.push_drop(p_endpoint text) returns void
language sql security definer set search_path = public as $$ delete from public.push_devices where endpoint = p_endpoint and profile_id = auth.uid() $$;
create or replace function public.push_night(p_quiet boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  insert into public.push_prefs (profile_id, night_quiet) values (auth.uid(), coalesce(p_quiet, true)) on conflict (profile_id) do update set night_quiet = excluded.night_quiet;
end;
$$;
create or replace function public.push_test() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.push_devices where profile_id = auth.uid()) then raise exception 'Activez d''abord les alertes sur cet appareil'; end if;
  if exists (select 1 from public.notifications where profile_id = auth.uid() and topic = 'essai-alerte' and created_at > now() - interval '30 seconds') then raise exception 'Attendez 30 secondes avant un nouvel essai'; end if;
  perform public.notif_send(auth.uid(), 'essai-alerte', 'Alerte d''essai', 'Les alertes Transvia arrivent bien sur cet appareil.', '/notifications', true);
end;
$$;

-- ---------- Extension et tâche ----------
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then execute 'create extension if not exists pg_net'; end if;
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    execute $c$select cron.schedule('transvia-alertes', '* * * * *', 'select public.push_sweep()')$c$;
  end if;
end $$;

-- ---------- Droits ----------
alter table public.push_devices enable row level security; alter table public.push_prefs enable row level security; alter table public.push_jobs enable row level security;
alter table public.push_keys enable row level security; alter table public.push_tickets enable row level security;
revoke all on public.push_devices, public.push_prefs, public.push_jobs, public.push_keys, public.push_tickets from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'push\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('push_state', 'push_save', 'push_drop', 'push_night', 'push_test') then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.proname in ('push_take', 'push_setup', 'push_done') then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
