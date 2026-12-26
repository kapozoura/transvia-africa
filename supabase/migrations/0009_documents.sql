-- Lot 9 — Dépôt des documents : pièce d'identité, pièces des rôles, papiers des véhicules.
-- Fichiers dans un espace de stockage PRIVÉ (photo ou PDF, 10 Mo maximum), lisibles par leur propriétaire et par les
-- modérateurs Transvia (admin, fondateur) seulement. Chaque ouverture par l'équipe est tracée dans admin_log.
-- Un document remplacé reste conservé (replaced_at) : on sait toujours sur quelle pièce une validation a été faite.
-- À partir de ce lot, plus aucune validation (identité, rôle, véhicule) n'est possible sans les fichiers.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('documents', 'documents', false, 10485760, array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']);

create type doc_subject as enum ('identite', 'role', 'vehicule');

create table public.documents (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  subject doc_subject not null,
  subject_ref text not null default '',                       -- rôle, identifiant du véhicule, ou vide pour l'identité
  label text not null,
  path text not null unique,
  mime text not null,
  size_bytes bigint not null,
  created_at timestamptz not null default now(),
  replaced_at timestamptz
);
create unique index documents_current_idx on public.documents (owner_id, subject, subject_ref, label) where replaced_at is null;
create index documents_subject_idx on public.documents (subject, subject_ref) where replaced_at is null;

-- ---------- Internes ----------
create or replace function public.doc_vehicle_owner(p_vehicle uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select owner_id from public.vtc_vehicles where id = p_vehicle
  union all select owner_id from public.fret_trucks where id = p_vehicle
  union all select owner_id from public.rental_vehicles where id = p_vehicle
  union all select c.owner_id from public.bus_vehicles v join public.bus_companies c on c.id = v.company_id where v.id = p_vehicle
  limit 1
$$;

-- Pièces exigées et absentes, pour un sujet donné.
create or replace function public.doc_missing(p_owner uuid, p_subject doc_subject, p_ref text) returns text[]
language sql stable security definer set search_path = public as $$
  select array_agg(l) from unnest(case p_subject
      when 'identite' then array['Pièce d''identité (recto)']
      when 'vehicule' then array['Carte grise', 'Assurance', 'Visite technique']
      else (select required_docs from public.role_catalog where role::text = p_ref) end) l
  where not exists (select 1 from public.documents d where d.owner_id = p_owner and d.subject = p_subject and d.subject_ref = p_ref
                    and d.label = l and d.replaced_at is null)
$$;

-- Appelée par la règle d'envoi de fichiers : dossier personnel, nom normalisé, compte actif, 100 fichiers au plus.
create or replace function public.doc_can_upload(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null
    and p_name ~ ('^' || auth.uid()::text || '/[0-9a-f-]{36}\.(jpg|png|webp|pdf)$')
    and exists (select 1 from public.profiles where id = auth.uid() and status = 'actif')
    and (select count(*) from storage.objects o where o.bucket_id = 'documents' and split_part(o.name, '/', 1) = auth.uid()::text) < 100
$$;

-- ---------- Règles du stockage : envoi dans son dossier, lecture par soi ou un modérateur ; ni modification ni suppression ----------
create policy documents_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'documents' and (select public.doc_can_upload(name)));
create policy documents_read on storage.objects for select to authenticated
  using (bucket_id = 'documents' and (split_part(name, '/', 1) = (select auth.uid())::text or (select public.is_moderator())));

-- ---------- Enregistrement et consultation ----------
create or replace function public.doc_register(p_subject doc_subject, p_ref text, p_label text, p_path text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_ref text := coalesce(p_ref, ''); v_meta jsonb; v_id uuid;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if p_subject = 'identite' then
    v_ref := '';
    if p_label is null or p_label not in ('Pièce d''identité (recto)', 'Pièce d''identité (verso)') then raise exception 'Document inconnu'; end if;
    if exists (select 1 from public.identity_checks where profile_id = v_uid and status = 'verifie') then raise exception 'Identité déjà vérifiée'; end if;
  elsif p_subject = 'role' then
    if not exists (select 1 from public.role_catalog where role::text = v_ref and p_label = any(required_docs)) then raise exception 'Document inconnu pour ce rôle'; end if;
  elsif p_subject = 'vehicule' then
    if p_label is null or p_label not in ('Carte grise', 'Assurance', 'Visite technique') then raise exception 'Document inconnu'; end if;
    if v_ref !~ '^[0-9a-f-]{36}$' or public.doc_vehicle_owner(v_ref::uuid) is distinct from v_uid then raise exception 'Véhicule introuvable'; end if;
  else raise exception 'Document inconnu';
  end if;
  if split_part(coalesce(p_path, ''), '/', 1) <> v_uid::text then raise exception 'Fichier introuvable'; end if;
  select metadata into v_meta from storage.objects where bucket_id = 'documents' and name = p_path;
  if not found then raise exception 'Fichier introuvable : recommencez l''envoi'; end if;
  if exists (select 1 from public.documents where path = p_path) then raise exception 'Fichier déjà enregistré'; end if;
  update public.documents set replaced_at = now()
   where owner_id = v_uid and subject = p_subject and subject_ref = v_ref and label = p_label and replaced_at is null;
  insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes)
  values (v_uid, p_subject, v_ref, p_label, p_path, coalesce(v_meta->>'mimetype', ''), coalesce((v_meta->>'size')::bigint, 0)) returning id into v_id;
  return v_id;
end;
$$;

-- Donne le chemin du fichier ; l'ouverture par l'équipe est journalisée.
create or replace function public.doc_open(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare d public.documents;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into d from public.documents where id = p_id;
  if not found or (d.owner_id <> auth.uid() and not public.is_moderator()) then raise exception 'Document introuvable'; end if;
  if d.owner_id <> auth.uid() then perform public.log_admin('document consulté', d.owner_id, d.label); end if;
  return d.path;
end;
$$;

-- ---------- Les validations exigent désormais les fichiers ----------
create or replace function public.submit_identity(p_doc_type text, p_doc_number text) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if exists (select 1 from public.identity_checks where profile_id = v_uid and status = 'verifie') then
    raise exception 'Identité déjà vérifiée';
  end if;
  if p_doc_type is null or p_doc_type not in ('CNI', 'Passeport', 'Attestation d''identité') then raise exception 'Type de pièce inconnu'; end if;
  if length(trim(coalesce(p_doc_number, ''))) < 5 then raise exception 'Numéro de pièce trop court'; end if;
  if public.doc_missing(v_uid, 'identite', '') is not null then raise exception 'Ajoutez d''abord la photo de votre pièce d''identité (recto)'; end if;
  insert into public.identity_checks (profile_id, doc_type, doc_number, status, reason, submitted_at, decided_at, decided_by)
  values (v_uid, p_doc_type, trim(p_doc_number), 'en_attente', null, now(), null, null)
  on conflict (profile_id) do update
    set doc_type = excluded.doc_type, doc_number = excluded.doc_number, status = 'en_attente',
        reason = null, submitted_at = now(), decided_at = null, decided_by = null;
end;
$$;

-- p_documents n'est plus une déclaration : seuls les fichiers déposés comptent. Le paramètre reste pour compatibilité.
create or replace function public.request_role(p_role transvia_role, p_documents text[]) returns void
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_req text[]; v_missing text[]; v_current role_status;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  if not exists (select 1 from public.identity_checks where profile_id = v_uid and status in ('en_attente', 'verifie')) then
    raise exception 'Soumettez d''abord votre pièce d''identité';
  end if;
  select required_docs into v_req from public.role_catalog where role = p_role;
  if not found then raise exception 'Rôle inconnu'; end if;
  v_missing := public.doc_missing(v_uid, 'role', p_role::text);
  if v_missing is not null then raise exception 'Fichiers manquants : %', array_to_string(v_missing, ', '); end if;
  select status into v_current from public.profile_roles where profile_id = v_uid and role = p_role;
  if v_current in ('en_attente', 'actif', 'suspendu') then raise exception 'Rôle déjà demandé ou actif'; end if;
  insert into public.profile_roles (profile_id, role, status, documents)
  values (v_uid, p_role, 'en_attente', v_req)
  on conflict (profile_id, role) do update
    set status = 'en_attente', documents = excluded.documents, reason = null,
        requested_at = now(), decided_at = null, decided_by = null;
end;
$$;

-- Garde-fou unique : aucune validation sans fichiers, quelle que soit la fonction qui l'écrit.
create or replace function public.doc_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_missing text[];
begin
  if tg_table_name = 'identity_checks' then
    v_missing := public.doc_missing(new.profile_id, 'identite', '');
  elsif tg_table_name = 'profile_roles' then
    v_missing := public.doc_missing(new.profile_id, 'role', new.role::text);
  else
    v_missing := public.doc_missing(public.doc_vehicle_owner(new.id), 'vehicule', new.id::text);
  end if;
  if v_missing is not null then raise exception 'Validation impossible, fichiers manquants : %', array_to_string(v_missing, ', '); end if;
  return new;
end;
$$;
create trigger doc_guard before update on public.identity_checks for each row
  when (new.status = 'verifie' and old.status is distinct from new.status) execute function public.doc_guard();
create trigger doc_guard before update on public.profile_roles for each row
  when (new.status = 'actif' and old.status = 'en_attente') execute function public.doc_guard();
create trigger doc_guard before update on public.bus_vehicles for each row
  when (new.approved and not old.approved) execute function public.doc_guard();
create trigger doc_guard before update on public.vtc_vehicles for each row
  when (new.approved and not old.approved) execute function public.doc_guard();
create trigger doc_guard before update on public.fret_trucks for each row
  when (new.approved and not old.approved) execute function public.doc_guard();
create trigger doc_guard before update on public.rental_vehicles for each row
  when (new.status = 'publiee' and old.status is distinct from new.status) execute function public.doc_guard();

-- ---------- Droits ----------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'doc\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('doc_register', 'doc_open', 'doc_can_upload') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;

alter table public.documents enable row level security;
create policy documents_select on public.documents for select to authenticated
  using (owner_id = (select auth.uid()) or (select public.is_moderator()));
revoke all on public.documents from anon, authenticated;
grant select (id, owner_id, subject, subject_ref, label, mime, size_bytes, created_at, replaced_at) on public.documents to authenticated;
