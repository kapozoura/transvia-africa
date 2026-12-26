-- Lot 10 — Dates de fin de validité, renouvellement et contrôle des documents.
-- Un document expiré ou refusé bloque les NOUVELLES activités (passer en ligne, accepter, publier, louer) ; ce qui est
-- déjà engagé va à son terme. Un document renouvelé sur un dossier déjà validé est « à vérifier » par l'équipe :
-- l'activité continue en attendant, et s'arrête s'il est refusé.

create type doc_review as enum ('initial', 'a_verifier', 'accepte', 'refuse');
alter table public.documents add column expires_on date, add column review doc_review not null default 'initial', add column review_reason text;
create index documents_expiry_idx on public.documents (expires_on) where replaced_at is null;
create index documents_review_idx on public.documents (created_at) where replaced_at is null and review = 'a_verifier';

create or replace function public.doc_today() returns date
language sql stable set search_path = public as $$ select (now() at time zone 'Africa/Abidjan')::date $$;

create or replace function public.doc_needs_expiry(p_label text) returns boolean
language sql immutable set search_path = public as $$
  select p_label like 'Assurance%' or p_label like 'Permis%' or p_label in ('Visite technique', 'Licence de transport', 'Autorisation de l''autorité')
$$;

-- Le dossier (rôle ou véhicule) est-il déjà validé par Transvia ?
create or replace function public.doc_is_approved(p_owner uuid, p_subject doc_subject, p_ref text) returns boolean
language sql stable security definer set search_path = public as $$
  select case p_subject
    when 'role' then exists (select 1 from public.profile_roles where profile_id = p_owner and role::text = p_ref and status in ('actif', 'suspendu'))
    when 'vehicule' then exists (select 1 from public.vtc_vehicles where id::text = p_ref and approved)
      or exists (select 1 from public.fret_trucks where id::text = p_ref and approved)
      or exists (select 1 from public.bus_vehicles where id::text = p_ref and approved)
      or exists (select 1 from public.rental_vehicles where id::text = p_ref and status = 'publiee')
    else false end
$$;

-- Pièces expirées ou refusées (null si tout va bien).
create or replace function public.doc_blocked(p_owner uuid, p_subject doc_subject, p_ref text) returns text[]
language sql stable security definer set search_path = public as $$
  select array_agg(label order by label) from public.documents
  where owner_id = p_owner and subject = p_subject and subject_ref = p_ref and replaced_at is null
    and (expires_on < public.doc_today() or review = 'refuse')
$$;

-- Pièces exigées et absentes : une pièce expirée ou refusée compte comme absente.
create or replace function public.doc_missing(p_owner uuid, p_subject doc_subject, p_ref text) returns text[]
language sql stable security definer set search_path = public as $$
  select array_agg(l) from unnest(case p_subject
      when 'identite' then array['Pièce d''identité (recto)']
      when 'vehicule' then array['Carte grise', 'Assurance', 'Visite technique']
      else (select required_docs from public.role_catalog where role::text = p_ref) end) l
  where not exists (select 1 from public.documents d where d.owner_id = p_owner and d.subject = p_subject and d.subject_ref = p_ref
                    and d.label = l and d.replaced_at is null and d.review <> 'refuse' and (d.expires_on is null or d.expires_on >= public.doc_today()))
$$;

drop function public.doc_register(doc_subject, text, text, text);
create or replace function public.doc_register(p_subject doc_subject, p_ref text, p_label text, p_path text, p_expires date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_ref text := coalesce(p_ref, ''); v_meta jsonb; v_id uuid; v_needs boolean := p_subject <> 'identite' and public.doc_needs_expiry(p_label);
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
  if v_needs and p_expires is null then raise exception 'Indiquez la date de fin de validité'; end if;
  if v_needs and p_expires < public.doc_today() then raise exception 'Ce document est déjà expiré'; end if;
  if v_needs and p_expires > public.doc_today() + 5500 then raise exception 'Date de fin de validité trop lointaine : vérifiez l''année'; end if;
  if split_part(coalesce(p_path, ''), '/', 1) <> v_uid::text then raise exception 'Fichier introuvable'; end if;
  select metadata into v_meta from storage.objects where bucket_id = 'documents' and name = p_path;
  if not found then raise exception 'Fichier introuvable : recommencez l''envoi'; end if;
  if exists (select 1 from public.documents where path = p_path) then raise exception 'Fichier déjà enregistré'; end if;
  update public.documents set replaced_at = now()
   where owner_id = v_uid and subject = p_subject and subject_ref = v_ref and label = p_label and replaced_at is null;
  insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes, expires_on, review)
  values (v_uid, p_subject, v_ref, p_label, p_path, coalesce(v_meta->>'mimetype', ''), coalesce((v_meta->>'size')::bigint, 0),
          case when v_needs then p_expires end, case when public.doc_is_approved(v_uid, p_subject, v_ref) then 'a_verifier' else 'initial' end::doc_review) returning id into v_id;
  return v_id;
end;
$$;

-- ---------- Blocage des nouvelles activités ----------
create or replace function public.doc_activity_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_vehicle uuid; v_role text; v_bad text[];
begin
  if tg_table_name = 'vtc_drivers' then v_owner := new.profile_id; v_vehicle := new.vehicle_id; v_role := 'chauffeur_vtc';
  elsif tg_table_name = 'vtc_rides' then v_owner := new.driver_id; v_vehicle := new.vehicle_id; v_role := 'chauffeur_vtc';
  elsif tg_table_name = 'fret_missions' then v_owner := new.driver_id; v_vehicle := new.truck_id; v_role := 'chauffeur_fret';
  elsif tg_table_name = 'carpool_trips' then v_owner := new.driver_id; v_role := 'conducteur_covoiturage';
  elsif tg_table_name = 'bus_departures' then v_vehicle := new.vehicle_id; v_owner := public.doc_vehicle_owner(new.vehicle_id); v_role := 'compagnie';
  else v_owner := new.owner_id; v_vehicle := new.vehicle_id;
  end if;
  v_bad := coalesce(case when v_role is not null then public.doc_blocked(v_owner, 'role', v_role) end, '{}')
        || coalesce(case when v_vehicle is not null then public.doc_blocked(v_owner, 'vehicule', v_vehicle::text) end, '{}');
  if cardinality(v_bad) > 0 then
    if tg_table_name = 'rental_bookings' then raise exception 'Véhicule indisponible'; end if;
    raise exception 'Document expiré ou refusé : %. Renouvelez-le pour continuer', array_to_string(v_bad, ', ');
  end if;
  return new;
end;
$$;
create trigger doc_activity before insert or update on public.vtc_drivers for each row when (new.online) execute function public.doc_activity_guard();
create trigger doc_activity before update on public.vtc_rides for each row
  when (new.status = 'acceptee' and old.status = 'demande') execute function public.doc_activity_guard();
create trigger doc_activity before update on public.fret_missions for each row
  when (new.status = 'acceptee' and old.status = 'disponible') execute function public.doc_activity_guard();
create trigger doc_activity before insert on public.carpool_trips for each row execute function public.doc_activity_guard();
create trigger doc_activity before insert on public.bus_departures for each row execute function public.doc_activity_guard();
create trigger doc_activity before insert on public.rental_bookings for each row execute function public.doc_activity_guard();

-- Un véhicule aux papiers bloqués disparaît de la recherche de location.
create or replace function public.rental_search(p_city text, p_start date, p_end date, p_kind rental_kind default null, p_with_driver boolean default false)
returns table (id uuid, kind rental_kind, model text, area text, description text, professional boolean, mine boolean,
               price_day_fcfa int, driver_fee_day_fcfa int, days int, rental_fcfa int, deposit_fcfa int, stars numeric, ratings bigint)
language plpgsql security definer set search_path = public as $$
declare v_days int := p_end - p_start + 1;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_start is null or p_end is null or p_start < public.rental_today() or p_end < p_start then raise exception 'Dates invalides'; end if;
  if v_days > 30 then raise exception 'Location de 30 jours maximum'; end if;
  perform public.rental_sweep();
  return query
  select v.id, v.kind, v.model, v.area, v.description, v.professional, v.owner_id = auth.uid(), v.price_day_fcfa, v.driver_fee_day_fcfa, v_days,
         v_days * (v.price_day_fcfa + case when p_with_driver then v.driver_fee_day_fcfa else 0 end),
         case when p_with_driver then 0 else v.deposit_fcfa end, s.a, s.c
  from public.rental_vehicles v
  cross join lateral (select round(avg(b.owner_stars), 1) a, count(b.owner_stars) c from public.rental_bookings b where b.vehicle_id = v.id) s
  where v.status = 'publiee' and v.available and v.city = p_city and (p_kind is null or v.kind = p_kind)
    and (case when p_with_driver then v.driver_fee_day_fcfa is not null else v.self_drive end)
    and exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id
                where r.profile_id = v.owner_id and r.role = 'loueur' and r.status = 'actif' and p.status = 'actif')
    and not public.rental_is_busy(v.id, p_start, p_end)
    and public.doc_blocked(v.owner_id, 'vehicule', v.id::text) is null
  order by v.price_day_fcfa, v.created_at limit 50;
end;
$$;

-- ---------- Équipe : contrôle des documents renouvelés ----------
create or replace function public.doc_decide(p_id uuid, p_accept boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare d public.documents;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_accept is null then raise exception 'Décision invalide'; end if;
  if not p_accept and coalesce(trim(p_reason), '') = '' then raise exception 'Motif obligatoire pour un refus'; end if;
  update public.documents set review = case when p_accept then 'accepte' else 'refuse' end::doc_review, review_reason = case when p_accept then null else trim(p_reason) end
   where id = p_id and review = 'a_verifier' and replaced_at is null returning * into d;
  if not found then raise exception 'Document introuvable, déjà traité ou remplacé'; end if;
  perform public.log_admin('document ' || case when p_accept then 'accepté' else 'refusé' end, d.owner_id, d.label || coalesce(' : ' || p_reason, ''));
end;
$$;

-- Mes documents à renouveler : refusés, expirés ou expirant sous 30 jours, pour mes rôles demandés et mes véhicules.
create or replace function public.doc_my_alerts() returns table (label text, about text, expires_on date, refused boolean, reason text)
language sql stable security definer set search_path = public as $$
  select d.label, case d.subject when 'role' then (select c.label from public.role_catalog c where c.role::text = d.subject_ref)
      else coalesce((select plate from public.vtc_vehicles where id::text = d.subject_ref), (select plate from public.fret_trucks where id::text = d.subject_ref),
                    (select plate from public.bus_vehicles where id::text = d.subject_ref), (select plate from public.rental_vehicles where id::text = d.subject_ref)) end,
    d.expires_on, d.review = 'refuse', d.review_reason
  from public.documents d
  where d.owner_id = auth.uid() and d.replaced_at is null and (d.review = 'refuse' or d.expires_on <= public.doc_today() + 30)
    and (d.subject = 'vehicule' or exists (select 1 from public.profile_roles r where r.profile_id = d.owner_id and r.role::text = d.subject_ref and r.status in ('actif', 'en_attente')))
  order by d.review = 'refuse' desc, d.expires_on
$$;

-- ---------- Droits ----------
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'doc\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('doc_register', 'doc_open', 'doc_can_upload', 'doc_decide', 'doc_my_alerts') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;
grant select (expires_on, review, review_reason) on public.documents to authenticated;
