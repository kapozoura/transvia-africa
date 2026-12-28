-- Lot 49 — Inscription guidée des partenaires : ce qui est fait et ce qui manque, calculé d'après l'état réel, jamais déclaré par la personne.

create table public.partner_starts (
  profile_id uuid not null references public.profiles(id) on delete cascade,
  role public.transvia_role not null references public.role_catalog(role),
  created_at timestamptz not null default now(),
  reminds int not null default 0,
  reminded_at timestamptz,
  primary key (profile_id, role)
);

-- Étapes dans l'ordre. state : fait, a_faire, attente (chez Transvia), refuse, plus_tard (après la validation).
create or replace function public.partner_state(p_uid uuid, p_role public.transvia_role) returns table (step text, state text, note text)
language plpgsql stable security definer set search_path = public as $$
declare v_id public.identity_checks; r public.profile_roles; v_miss text[]; v_open boolean; v_space boolean; v_n int := 0; v_ok int := 0; v_bad text; v_live boolean := false; v_ids uuid[] := '{}'; v_steps text[]; v_none text;
begin
  select * into v_id from public.identity_checks where profile_id = p_uid;
  select * into r from public.profile_roles where profile_id = p_uid and role = p_role;
  v_miss := public.doc_missing(p_uid, 'role', p_role::text);
  v_open := coalesce(r.status = 'actif', false);
  v_none := case when v_open then 'a_faire' else 'plus_tard' end;
  return query select 'identite', case when v_id.status = 'verifie' or exists (select 1 from public.profiles where id = p_uid and id_verified) then 'fait' when v_id.status = 'en_attente' then 'attente' when v_id.status = 'refuse' then 'refuse' else 'a_faire' end, case when v_id.status = 'refuse' then v_id.reason end;
  return query select 'pieces', case when v_miss is null then 'fait' else 'a_faire' end, array_to_string(v_miss, ', ');
  return query select 'validation', case when r.status = 'actif' then 'fait' when r.status = 'en_attente' then 'attente' when r.status in ('refuse', 'suspendu') then 'refuse' else 'a_faire' end, case when r.status in ('refuse', 'suspendu') then r.reason end;

  -- Ce que chaque métier doit installer.
  if p_role = 'conducteur_covoiturage' then
    v_steps := array['vehicule', 'controle', 'lancement'];
    select array_agg(id), count(*), count(*) filter (where approved) into v_ids, v_n, v_ok from public.carpool_vehicles where owner_id = p_uid and active;
    v_live := exists (select 1 from public.carpool_trips where driver_id = p_uid);
  elsif p_role = 'chauffeur_vtc' then
    v_steps := array['vehicule', 'controle', 'lancement'];
    select array_agg(v.id) filter (where v.owner_id = p_uid), count(*), count(*) filter (where v.approved) into v_ids, v_n, v_ok from public.vtc_vehicles v where v.owner_id = p_uid or exists (select 1 from public.vtc_assignments a where a.vehicle_id = v.id and a.driver_id = p_uid and a.status = 'active');
    v_live := exists (select 1 from public.vtc_drivers where profile_id = p_uid and vehicle_id is not null);
  elsif p_role = 'chauffeur_fret' then
    v_steps := array['vehicule', 'controle', 'lancement'];
    select array_agg(id), count(*), count(*) filter (where approved) into v_ids, v_n, v_ok from public.fret_trucks where owner_id = p_uid;
    v_live := exists (select 1 from public.fret_missions where carrier_id = p_uid) or exists (select 1 from public.fret_offers where carrier_id = p_uid);
  elsif p_role = 'flotte_vtc' then
    v_steps := array['espace', 'vehicule', 'controle', 'lancement'];
    v_space := exists (select 1 from public.vtc_fleets where owner_id = p_uid);
    select array_agg(id), count(*), count(*) filter (where approved) into v_ids, v_n, v_ok from public.vtc_vehicles where owner_id = p_uid;
    v_live := exists (select 1 from public.vtc_assignments a join public.vtc_vehicles v on v.id = a.vehicle_id where v.owner_id = p_uid and a.status = 'active');
  elsif p_role = 'flotte_fret' then
    v_steps := array['espace', 'vehicule', 'controle', 'lancement'];
    v_space := exists (select 1 from public.fret_fleets where owner_id = p_uid);
    select array_agg(id), count(*), count(*) filter (where approved) into v_ids, v_n, v_ok from public.fret_trucks where owner_id = p_uid;
    v_live := exists (select 1 from public.fret_drivers where fleet_id = p_uid and status = 'active');
  elsif p_role = 'compagnie' then
    v_steps := array['espace', 'vehicule', 'controle', 'lancement'];
    v_space := exists (select 1 from public.bus_companies where owner_id = p_uid);
    select array_agg(v.id), count(*), count(*) filter (where v.approved) into v_ids, v_n, v_ok from public.bus_vehicles v join public.bus_companies c on c.id = v.company_id where c.owner_id = p_uid;
    v_live := exists (select 1 from public.bus_departures d join public.bus_companies c on c.id = d.company_id where c.owner_id = p_uid);
  elsif p_role = 'loueur' then
    v_steps := array['vehicule', 'controle'];
    select array_agg(id), count(*), count(*) filter (where status = 'publiee'), max(reason) filter (where status = 'refusee') into v_ids, v_n, v_ok, v_bad from public.rental_vehicles where owner_id = p_uid and status <> 'retiree';
  elsif p_role = 'operateur_tp' then
    v_steps := array['espace', 'vehicule', 'controle'];
    v_space := exists (select 1 from public.tp_operators where profile_id = p_uid);
    select count(*), count(*) filter (where status = 'publiee'), max(reason) filter (where status = 'refusee') into v_n, v_ok, v_bad from public.tp_lines where operator_id = p_uid;
  elsif p_role = 'point_relais' then
    v_steps := array['espace', 'controle'];
    select count(*), count(*) filter (where status = 'publie'), max(reason) filter (where status = 'refuse') into v_n, v_ok, v_bad from public.colis_relays where owner_id = p_uid;
    v_space := v_n > 0;
  elsif p_role = 'coursier' then
    v_steps := array['espace', 'lancement'];
    v_space := exists (select 1 from public.colis_couriers where profile_id = p_uid) or exists (select 1 from public.colis_staff where profile_id = p_uid);
    v_live := exists (select 1 from public.colis_couriers where profile_id = p_uid and online) or exists (select 1 from public.colis_legs where courier_id = p_uid);
  elsif p_role = 'chauffeur_autocar' then
    v_steps := array['employeur'];
    v_live := exists (select 1 from public.bus_drivers where profile_id = p_uid);
  else
    v_steps := array['employeur'];
    v_live := exists (select 1 from public.fret_drivers where driver_id = p_uid and status = 'active');
  end if;

  if 'espace' = any(v_steps) then return query select 'espace', case when v_space then 'fait' else v_none end, null::text; end if;
  if 'vehicule' = any(v_steps) then return query select 'vehicule', case when v_n > 0 then 'fait' else v_none end, null::text; end if;
  if 'controle' = any(v_steps) then
    -- Un véhicule sans tous ses papiers attend la personne, pas Transvia. Une ligne ou un point relais n'a pas de papiers à part.
    v_miss := (select array_agg(distinct l) from unnest(v_ids) i, unnest(public.doc_missing(p_uid, 'vehicule', i::text)) l);
    return query select 'controle', case when v_ok > 0 then 'fait' when v_n = 0 then 'plus_tard' when v_miss is not null and not exists (select 1 from unnest(v_ids) i where public.doc_missing(p_uid, 'vehicule', i::text) is null) then 'a_faire' when v_bad is not null then 'refuse' else 'attente' end,
      case when v_ok > 0 or v_n = 0 then null when v_miss is not null and not exists (select 1 from unnest(v_ids) i where public.doc_missing(p_uid, 'vehicule', i::text) is null) then array_to_string(v_miss, ', ') else v_bad end;
  end if;
  if 'lancement' = any(v_steps) then return query select 'lancement', case when v_live then 'fait' when v_open and ('controle' <> all(v_steps) or v_ok > 0) and coalesce(v_space, true) then 'a_faire' else 'plus_tard' end, null::text; end if;
  if 'employeur' = any(v_steps) then return query select 'employeur', case when v_live then 'fait' else v_none end, null::text; end if;
end;
$$;

create or replace function public.partner_start(p_role public.transvia_role) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  insert into public.partner_starts (profile_id, role) values (auth.uid(), p_role) on conflict do nothing;
end;
$$;
create or replace function public.partner_stop(p_role public.transvia_role) returns void
language sql security definer set search_path = public as $$ delete from public.partner_starts where profile_id = auth.uid() and role = p_role $$;

-- Mes démarches : métiers commencés ici, ou rôle déjà demandé dans Mon compte.
create or replace function public.partner_mine() returns table (role text, started boolean, steps jsonb)
language sql stable security definer set search_path = public as $$
  select x.role::text, exists (select 1 from public.partner_starts s where s.profile_id = auth.uid() and s.role = x.role), (select jsonb_agg(jsonb_build_object('step', p.step, 'state', p.state, 'note', p.note)) from public.partner_state(auth.uid(), x.role) p)
  from (select s.role from public.partner_starts s where s.profile_id = auth.uid() union select r.role from public.profile_roles r where r.profile_id = auth.uid()) x join public.role_catalog c on c.role = x.role order by c.sort_order
$$;

-- Équipe chargée des validations : dossiers pas encore finis, avec de quoi appeler la personne.
create or replace function public.partner_board() returns table (profile_id uuid, full_name text, phone text, email text, city text, role text, since timestamptz, steps jsonb, reminded_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'fondateur']);
  return query select p.id, p.full_name, p.phone, u.email::text, p.city, x.role::text, x.at, s.j, x.rem
  from (select t.profile_id pid, t.role, min(t.at) at, max(t.rem) rem from (select s.profile_id, s.role, s.created_at at, s.reminded_at rem from public.partner_starts s union all select r.profile_id, r.role, r.requested_at, null from public.profile_roles r where r.status <> 'suspendu') t group by 1, 2) x
  join public.profiles p on p.id = x.pid and p.status = 'actif' join auth.users u on u.id = p.id
  cross join lateral (select jsonb_agg(jsonb_build_object('step', q.step, 'state', q.state, 'note', q.note)) j, bool_and(q.state = 'fait') fini from public.partner_state(x.pid, x.role) q) s
  where not s.fini order by x.at desc limit 100;
end;
$$;

-- Deux rappels au plus, seulement quand c'est à la personne d'agir.
create or replace function public.partner_remind() returns int
language plpgsql security definer set search_path = public as $$
declare s public.partner_starts; n int := 0;
begin
  if coalesce(current_setting('transvia.tick', true), '') <> 'on' then raise exception 'Réservé aux tâches automatiques'; end if;
  for s in select x.* from public.partner_starts x join public.profiles p on p.id = x.profile_id and p.status = 'actif' where x.reminds < 2 and coalesce(x.reminded_at + interval '5 days', x.created_at + interval '2 days') < now() order by x.created_at limit 200 for update of x skip locked loop
    -- Déjà fini ou chez Transvia : on repassera dans 5 jours, sans compter un rappel.
    if exists (select 1 from public.partner_state(s.profile_id, s.role) q where q.state in ('a_faire', 'refuse')) and not exists (select 1 from public.profile_roles r where r.profile_id = s.profile_id and r.role = s.role and r.status = 'suspendu') then
      update public.partner_starts set reminds = reminds + 1, reminded_at = now() where profile_id = s.profile_id and role = s.role;
      perform public.notif_send(s.profile_id, 'aide-partenaire:' || s.role, 'Votre dossier partenaire vous attend', (select label from public.role_catalog where role = s.role), '/partenaire/' || s.role);
      n := n + 1;
    else update public.partner_starts set reminded_at = now() where profile_id = s.profile_id and role = s.role; end if;
  end loop;
  return n;
end;
$$;

create or replace function public.sys_tick() returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; n int; v jsonb := '{}';
begin
  perform set_config('transvia.tick', 'on', true);
  foreach f in array array['bus_remind', 'vtc_sweep', 'carpool_release', 'fret_sweep', 'rental_sweep', 'tp_sweep', 'vtc_series_run', 'maint_remind', 'colis_unkeep', 'svc_sweep', 'corp_invoice_run', 'bus_guarantee_run', 'wish_sweep', 'partner_remind'] loop
    begin execute format('select public.%I()', f) into n; v := v || jsonb_build_object(f, n);
    exception when others then v := v || jsonb_build_object(f, 'ERREUR ' || sqlerrm); raise warning 'sys_tick % : %', f, sqlerrm; end;                                  -- un service en panne n'arrête pas les autres
  end loop;
  delete from public.bus_holds where expires_at < now() - interval '1 hour';
  delete from public.sec_pin_unlocks where until < now() - interval '1 hour';
  delete from public.sec_logins l where first_at < now() - interval '90 days' and not exists (select 1 from auth.sessions s where s.id = l.session_id);
  perform set_config('transvia.tick', '', true);
  return v;
end;
$$;

alter table public.partner_starts enable row level security;
revoke all on public.partner_starts from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('partner_state', 'partner_start', 'partner_stop', 'partner_mine', 'partner_board', 'partner_remind') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('partner_state', 'partner_remind') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
