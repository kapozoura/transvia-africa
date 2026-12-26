-- Lot 11 — Aide et messagerie avec l'équipe ; acceptation des conditions à l'inscription.
-- Un visiteur sans compte peut écrire (il laisse un contact) ; un utilisateur connecté suit la conversation sur le site.

create type support_status as enum ('ouverte', 'repondue', 'fermee');

create table public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique,
  profile_id uuid references public.profiles(id),
  contact_name text not null,
  contact text,                                               -- téléphone ou e-mail d'un visiteur sans compte
  category text not null check (category in ('compte', 'paiement', 'reservation', 'securite', 'documents', 'autre')),
  service_ref text,                                           -- référence d'un colis, d'un billet, d'une course…
  status support_status not null default 'ouverte',
  seen boolean not null default true,                         -- la dernière réponse de l'équipe a été vue
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (profile_id is not null or contact is not null)
);
create index support_tickets_profile_idx on public.support_tickets (profile_id, updated_at desc);
create index support_tickets_open_idx on public.support_tickets (updated_at) where status = 'ouverte';

create table public.support_messages (
  id bigint generated always as identity primary key,
  ticket_id uuid not null references public.support_tickets(id),
  from_team boolean not null,
  author_id uuid references public.profiles(id),
  body text not null check (length(trim(body)) between 2 and 2000),
  at timestamptz not null default now()
);
create index support_messages_ticket_idx on public.support_messages (ticket_id, id);

create or replace function public.sup_create(p_category text, p_message text, p_service_ref text default null, p_name text default null, p_contact text default null) returns text
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_id uuid; v_ref text; v_name text; v_contact text;
begin
  if p_category is null or p_category not in ('compte', 'paiement', 'reservation', 'securite', 'documents', 'autre') then raise exception 'Choisissez un sujet'; end if;
  if length(trim(coalesce(p_message, ''))) not between 10 and 2000 then raise exception 'Message de 10 à 2 000 caractères'; end if;
  if v_uid is not null then
    select full_name into v_name from public.profiles where id = v_uid;
    if (select count(*) from public.support_tickets where profile_id = v_uid and created_at > now() - interval '24 hours') >= 10 then
      raise exception 'Vous avez déjà ouvert 10 demandes aujourd''hui : complétez l''une d''elles';
    end if;
  else
    v_name := trim(coalesce(p_name, '')); v_contact := lower(trim(coalesce(p_contact, '')));
    if length(v_name) not between 2 and 80 then raise exception 'Indiquez votre nom'; end if;
    if v_contact !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' and v_contact !~ '^\+?[0-9][0-9 .-]{7,19}$' or length(v_contact) > 120 then raise exception 'Indiquez un téléphone ou un e-mail valide pour la réponse'; end if;
    -- freins contre les envois en masse : par contact, puis au total pour les visiteurs sans compte
    if (select count(*) from public.support_tickets where contact = v_contact and created_at > now() - interval '24 hours') >= 3
       or (select count(*) from public.support_tickets where profile_id is null and created_at > now() - interval '1 hour') >= 60 then
      raise exception 'Trop de messages pour le moment : réessayez plus tard';
    end if;
  end if;
  v_ref := 'AID-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  insert into public.support_tickets (ref, profile_id, contact_name, contact, category, service_ref)
  values (v_ref, v_uid, coalesce(nullif(v_name, ''), 'Sans nom'), v_contact, p_category, left(nullif(upper(trim(coalesce(p_service_ref, ''))), ''), 40)) returning id into v_id;
  insert into public.support_messages (ticket_id, from_team, author_id, body) values (v_id, false, v_uid, trim(p_message));
  return v_ref;
end;
$$;

create or replace function public.sup_reply(p_ticket uuid, p_message text) returns void
language plpgsql security definer set search_path = public as $$
declare t public.support_tickets; v_team boolean;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if length(trim(coalesce(p_message, ''))) not between 2 and 2000 then raise exception 'Message de 2 à 2 000 caractères'; end if;
  select * into t from public.support_tickets where id = p_ticket for update;
  if not found or (t.profile_id is distinct from auth.uid() and not public.is_moderator()) then raise exception 'Demande introuvable'; end if;
  if t.status = 'fermee' then raise exception 'Demande terminée : ouvrez-en une nouvelle'; end if;
  v_team := t.profile_id is distinct from auth.uid();
  if v_team and t.profile_id is null then raise exception 'Cette personne n''a pas de compte : contactez-la directement, puis terminez la demande'; end if;
  if not v_team and (select count(*) from public.support_messages where ticket_id = p_ticket and not from_team and at > now() - interval '1 hour') >= 20 then
    raise exception 'Trop de messages pour le moment : attendez notre réponse';
  end if;
  insert into public.support_messages (ticket_id, from_team, author_id, body) values (p_ticket, v_team, auth.uid(), trim(p_message));
  update public.support_tickets set status = case when v_team then 'repondue' else 'ouverte' end::support_status, seen = not v_team, updated_at = now() where id = p_ticket;
end;
$$;

create or replace function public.sup_close(p_ticket uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  update public.support_tickets set status = 'fermee', updated_at = now()
   where id = p_ticket and status <> 'fermee' and (profile_id = auth.uid() or public.is_moderator());
  if not found then raise exception 'Demande introuvable ou déjà terminée'; end if;
end;
$$;

create or replace function public.sup_mark_seen() returns void
language sql security definer set search_path = public as $$
  update public.support_tickets set seen = true where profile_id = auth.uid() and not seen
$$;

-- ---------- Conditions d'utilisation ----------
alter table public.profiles add column terms_version text, add column terms_accepted_at timestamptz;
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, phone, city, terms_version, terms_accepted_at)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name', ''), new.raw_user_meta_data->>'phone', new.raw_user_meta_data->>'city',
          left(new.raw_user_meta_data->>'terms_version', 30), case when new.raw_user_meta_data->>'terms_version' is not null then now() end)
  on conflict (id) do nothing;
  insert into public.wallets (profile_id) values (new.id) on conflict do nothing;
  return new;
end;
$$;

-- ---------- Droits ----------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'sup\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
    if f.proname = 'sup_create' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;

alter table public.support_tickets enable row level security;
alter table public.support_messages enable row level security;
create policy support_tickets_select on public.support_tickets for select to authenticated
  using (profile_id = (select auth.uid()) or (select public.is_moderator()));
create policy support_messages_select on public.support_messages for select to authenticated
  using (exists (select 1 from public.support_tickets t where t.id = ticket_id));
revoke all on public.support_tickets, public.support_messages from anon, authenticated;
grant select on public.support_tickets to authenticated;
grant select (id, ticket_id, from_team, body, at) on public.support_messages to authenticated;
