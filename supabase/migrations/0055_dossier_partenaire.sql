-- Lot 53 — Fiche unique d'un partenaire pour l'équipe : tout voir, puis accepter ou refuser au même endroit.

-- Une pièce est « vue » quand un membre de l'équipe l'a ouverte. Colonnes non lisibles par la personne.
alter table public.documents add column seen_at timestamptz, add column seen_by uuid;

do $$
declare x record; d text; n text;
begin
  for x in select * from (values
    ('doc_open', 'perform public.log_admin(''document consulté'', d.owner_id, d.label); end if;', 'perform public.log_admin(''document consulté'', d.owner_id, d.label); update public.documents set seen_at = now(), seen_by = auth.uid() where id = p_id and seen_at is null and public.is_moderator(); end if;'),
    -- L'historique d'un partenaire doit montrer ses véhicules approuvés.
    ('bus_approve_vehicle', 'end, null, p_vehicle::text)', 'end, public.doc_vehicle_owner(p_vehicle), p_vehicle::text)'),
    ('vtc_approve_vehicle', 'end, null, p_vehicle::text)', 'end, public.doc_vehicle_owner(p_vehicle), p_vehicle::text)'),
    ('fret_approve_truck', 'end, null, p_truck::text)', 'end, public.doc_vehicle_owner(p_truck), p_truck::text)'),
    -- Une pièce refusée se corrige sur la page du métier.
    ('notif_on_change', 'new.review_reason, ''/compte'')', 'new.review_reason, case new.subject when ''role'' then ''/partenaire/'' || new.subject_ref when ''vehicule'' then ''/partenaire'' else ''/compte'' end)')
  ) v(f, a, b) loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = x.f;
    n := replace(d, x.a, x.b);
    if n = d then raise exception 'Lot 53 : % n''a pas été corrigée', x.f; end if;
    execute n;
  end loop;
end $$;

-- Tous les véhicules d'une personne, quel que soit le service.
create or replace function public.dossier_vehicles(p_id uuid) returns table (id uuid, kind text, plate text, what text, ok boolean, state text, reason text)
language sql stable security definer set search_path = public as $$
  select v.id, 'autocar', v.plate, v.model || ', ' || v.seats || ' places', v.approved, null::text, null::text from public.bus_vehicles v join public.bus_companies c on c.id = v.company_id where c.owner_id = p_id
  union all select v.id, 'vtc', v.plate, v.model || ', ' || v.category, v.approved, null, null from public.vtc_vehicles v where v.owner_id = p_id
  union all select v.id, 'covoiturage', v.plate, concat_ws(', ', v.model, v.color, v.year), v.approved, null, null from public.carpool_vehicles v where v.owner_id = p_id and v.active
  union all select v.id, 'fret', v.plate, v.model || ', ' || v.payload_kg || ' kg', v.approved, null, null from public.fret_trucks v where v.owner_id = p_id
  union all select v.id, 'location', v.plate, v.model || ', ' || v.area || ', ' || v.city || ', ' || v.price_day_fcfa || ' FCFA par jour', v.status = 'publiee', v.status::text, v.reason from public.rental_vehicles v where v.owner_id = p_id and v.status <> 'retiree'
$$;

-- Ce qui doit alerter avant de valider : même pièce, même téléphone ou même plaque sur un autre compte.
create or replace function public.dossier_alerts(p_id uuid) returns table (kind text, other_id uuid, other_name text, blocked boolean, what text)
language sql stable security definer set search_path = public as $$
  with me as (select p.id, right(regexp_replace(p.phone, '[^0-9]', '', 'g'), 10) tel, upper(regexp_replace(i.doc_number, '[^A-Za-z0-9]', '', 'g')) num from public.profiles p left join public.identity_checks i on i.profile_id = p.id where p.id = p_id)
  select 'piece', p.id, p.full_name, p.status = 'bloque', i.doc_type from me join public.identity_checks i on i.profile_id <> me.id and length(me.num) >= 5 and upper(regexp_replace(i.doc_number, '[^A-Za-z0-9]', '', 'g')) = me.num join public.profiles p on p.id = i.profile_id
  union all select 'telephone', p.id, p.full_name, p.status = 'bloque', p.phone from me join public.profiles p on p.id <> me.id and length(me.tel) >= 8 and right(regexp_replace(p.phone, '[^0-9]', '', 'g'), 10) = me.tel
  union all select distinct 'plaque', p.id, p.full_name, p.status = 'bloque', v.plate from me cross join lateral public.dossier_vehicles(me.id) v
    join (select owner_id, plate from public.vtc_vehicles union all select owner_id, plate from public.fret_trucks union all select owner_id, plate from public.rental_vehicles where status <> 'retiree' union all select owner_id, plate from public.carpool_vehicles where active union all select c.owner_id, b.plate from public.bus_vehicles b join public.bus_companies c on c.id = b.company_id) o
      on upper(regexp_replace(o.plate, '[^A-Za-z0-9]', '', 'g')) = upper(regexp_replace(v.plate, '[^A-Za-z0-9]', '', 'g')) and o.owner_id <> me.id
    join public.profiles p on p.id = o.owner_id
$$;

create or replace function public.dossier(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  perform public.pil_check(array['admin', 'fondateur']);
  select jsonb_build_object('id', p.id, 'name', p.full_name, 'phone', p.phone, 'email', u.email, 'city', p.city, 'status', p.status, 'blocked_reason', p.blocked_reason, 'since', p.created_at, 'verified', p.id_verified, 'staff', p.staff_role is not null, 'mine', p.id = auth.uid(),
    'identity', (select jsonb_build_object('type', i.doc_type, 'number', i.doc_number, 'status', i.status, 'reason', i.reason, 'at', i.submitted_at) from public.identity_checks i where i.profile_id = p_id),
    'roles', (select coalesce(jsonb_agg(jsonb_build_object('role', x.role, 'status', r.status, 'reason', r.reason, 'at', r.requested_at, 'required', c.required_docs, 'steps', (select jsonb_agg(jsonb_build_object('step', s.step, 'state', s.state, 'note', s.note)) from public.partner_state(p_id, x.role) s)) order by c.sort_order), '[]')
      from (select s.role from public.partner_starts s where s.profile_id = p_id union select r.role from public.profile_roles r where r.profile_id = p_id) x join public.role_catalog c on c.role = x.role left join public.profile_roles r on r.profile_id = p_id and r.role = x.role),
    'docs', (select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'subject', d.subject, 'ref', d.subject_ref, 'label', d.label, 'mime', d.mime, 'at', d.created_at, 'expires_on', d.expires_on, 'review', d.review, 'reason', d.review_reason, 'seen_at', d.seen_at, 'late', d.expires_on < public.doc_today()) order by d.subject, d.label), '[]') from public.documents d where d.owner_id = p_id and d.replaced_at is null),
    'vehicles', (select coalesce(jsonb_agg(to_jsonb(x) || jsonb_build_object('missing', public.doc_missing(p_id, 'vehicule', x.id::text)) order by x.kind, x.plate), '[]') from public.dossier_vehicles(p_id) x),
    'spaces', (select coalesce(jsonb_agg(x), '[]') from (select 'Compagnie : ' || c.name x from public.bus_companies c where c.owner_id = p_id union all select 'Flotte VTC : ' || f.name from public.vtc_fleets f where f.owner_id = p_id union all select 'Flotte Fret : ' || f.name from public.fret_fleets f where f.owner_id = p_id union all select 'Réseau : ' || o.name from public.tp_operators o where o.profile_id = p_id
      union all select 'Point relais : ' || r.name || ', ' || r.zone || case r.status when 'en_validation' then ' (à valider)' when 'refuse' then ' (refusé)' else '' end from public.colis_relays r where r.owner_id = p_id union all select 'Lignes à valider : ' || count(*) from public.tp_lines l where l.operator_id = p_id and l.status = 'en_validation' having count(*) > 0) s),
    'alerts', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from public.dossier_alerts(p_id) a),
    'reports', (select count(*) from public.sec_incidents s where s.target_id = p_id and s.status = 'confirme'),
    'tickets', (select count(*) from public.support_tickets t where t.profile_id = p_id and t.status = 'ouverte'),
    'history', (select coalesce(jsonb_agg(to_jsonb(h) order by h.created_at desc), '[]') from (select l.action, case when l.detail !~ '^[0-9a-f]{8}-[0-9a-f-]{27}$' then l.detail end detail, l.created_at, a.full_name who from public.admin_log l left join public.profiles a on a.id = l.actor_id where l.target_profile_id = p_id and l.action <> 'document consulté' order by l.created_at desc limit 40) h))
    into v from public.profiles p join auth.users u on u.id = p.id where p.id = p_id;
  if v is null then raise exception 'Personne introuvable'; end if;
  return v;
end;
$$;

-- Refuser une seule pièce, avec son motif : la personne sait exactement quoi refaire. Ce qui attendait cette pièce est renvoyé avec le même motif.
create or replace function public.dossier_doc_refuse(p_doc uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare d public.documents; v_why text := left(trim(coalesce(p_reason, '')), 300);
begin
  perform public.pil_check(array['admin', 'fondateur']);
  if length(v_why) < 5 then raise exception 'Expliquez ce qui ne va pas sur cette pièce'; end if;
  select * into d from public.documents where id = p_doc and replaced_at is null for update;
  if not found then raise exception 'Cette pièce a été remplacée : rechargez la page'; end if;
  if d.review = 'refuse' then raise exception 'Cette pièce est déjà refusée'; end if;
  if d.subject = 'identite' and exists (select 1 from public.identity_checks where profile_id = d.owner_id and status = 'verifie') then raise exception 'L''identité est déjà vérifiée : bloquez le compte si elle est fausse'; end if;
  update public.documents set review = 'refuse', review_reason = v_why where id = p_doc;
  perform public.log_admin('document refusé', d.owner_id, d.label || ' : ' || v_why);
  if d.subject = 'identite' and exists (select 1 from public.identity_checks where profile_id = d.owner_id and status = 'en_attente') then perform public.decide_identity(d.owner_id, 'refuse', d.label || ' : ' || v_why);
  elsif d.subject = 'role' and exists (select 1 from public.profile_roles where profile_id = d.owner_id and role::text = d.subject_ref and status = 'en_attente') then perform public.decide_role(d.owner_id, d.subject_ref::public.transvia_role, 'refuse', d.label || ' : ' || v_why); end if;
end;
$$;

-- Tout accepter en une fois, seulement si l'équipe a ouvert chaque pièce et si rien n'est suspect.
create or replace function public.dossier_accept(p_id uuid) returns text
language plpgsql security definer set search_path = public as $$
declare v_unseen text; v_done text[] := '{}'; r record;
begin
  perform public.pil_check(array['admin', 'fondateur']);
  perform 1 from public.profiles where id = p_id and status = 'actif' for update;
  if not found then raise exception 'Compte introuvable ou bloqué'; end if;
  if exists (select 1 from public.dossier_alerts(p_id) where kind in ('piece', 'plaque') or blocked) then raise exception 'Ce dossier ressemble à un autre compte : regardez les alertes, puis décidez point par point'; end if;
  select string_agg(distinct d.label, ', ') into v_unseen from public.documents d where d.owner_id = p_id and d.replaced_at is null and d.seen_at is null and d.review <> 'refuse' and (
    (d.subject = 'identite' and exists (select 1 from public.identity_checks i where i.profile_id = p_id and i.status = 'en_attente')) or d.review = 'a_verifier'
    or (d.subject = 'role' and exists (select 1 from public.profile_roles x where x.profile_id = p_id and x.status = 'en_attente' and x.role::text = d.subject_ref))
    or (d.subject = 'vehicule' and exists (select 1 from public.dossier_vehicles(p_id) x where not x.ok and coalesce(x.state, '') <> 'refusee' and x.id::text = d.subject_ref and public.doc_missing(p_id, 'vehicule', x.id::text) is null)));
  if v_unseen is not null then raise exception 'Ouvrez d''abord ces pièces : %', v_unseen; end if;
  if exists (select 1 from public.identity_checks where profile_id = p_id and status = 'en_attente') then perform public.decide_identity(p_id, 'verifie', null); v_done := v_done || 'identité'::text; end if;
  for r in select x.role, c.label from public.profile_roles x join public.role_catalog c on c.role = x.role where x.profile_id = p_id and x.status = 'en_attente' order by c.sort_order loop perform public.decide_role(p_id, r.role, 'actif', null); v_done := v_done || r.label; end loop;
  for r in select id from public.documents where owner_id = p_id and replaced_at is null and review = 'a_verifier' loop perform public.doc_decide(r.id, true, null); v_done := v_done || 'document renouvelé'::text; end loop;
  for r in select * from public.dossier_vehicles(p_id) x where not x.ok and coalesce(x.state, '') <> 'refusee' and public.doc_missing(p_id, 'vehicule', x.id::text) is null loop
    if r.kind = 'autocar' then perform public.bus_approve_vehicle(r.id, true); elsif r.kind = 'vtc' then perform public.vtc_approve_vehicle(r.id, true); elsif r.kind = 'covoiturage' then perform public.carpool_vehicle_approve(r.id, true); elsif r.kind = 'fret' then perform public.fret_approve_truck(r.id, true); else perform public.rental_decide_vehicle(r.id, true, null); end if;
    v_done := v_done || r.plate;
  end loop;
  if cardinality(v_done) = 0 then raise exception 'Rien n''attend votre accord dans ce dossier'; end if;
  return array_to_string(v_done, ', ');
end;
$$;

-- Note interne, visible par l'équipe dans l'historique et le journal. Jamais montrée à la personne.
create or replace function public.dossier_note(p_id uuid, p_text text) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'fondateur']);
  if length(trim(coalesce(p_text, ''))) < 3 then raise exception 'Écrivez une note'; end if;
  if not exists (select 1 from public.profiles where id = p_id) then raise exception 'Personne introuvable'; end if;
  perform public.log_admin('note', p_id, left(trim(p_text), 500));
end;
$$;

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname = 'dossier' or p.proname like 'dossier\_%') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('dossier_vehicles', 'dossier_alerts') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
