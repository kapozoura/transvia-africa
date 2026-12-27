-- Lot 36 : contrôle avant ouverture. Nom protégé après vérification d'identité, droits des visiteurs réduits, règles de lecture et recherches plus rapides.

-- ========================= NOM PROTÉGÉ =========================
-- Une identité vérifiée vaut pour un nom : la personne ne peut plus le changer seule. L'équipe le corrige, avec un motif noté au journal.
create or replace function public.profile_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is distinct from new.id or coalesce(current_setting('transvia.rename', true), '') = 'on' then return new; end if;
  if new.full_name is distinct from old.full_name then
    if old.id_verified then raise exception 'Votre identité est vérifiée : pour changer de nom, écrivez à l''équipe depuis la page Aide'; end if;
    if length(trim(coalesce(new.full_name, ''))) not between 2 and 80 then raise exception 'Nom complet de 2 à 80 caractères'; end if;
  end if;
  if new.phone is distinct from old.phone and new.phone is not null and new.phone !~ '^\+?[0-9][0-9 .()-]{6,21}$' then raise exception 'Numéro de téléphone invalide'; end if;
  if new.city is distinct from old.city and length(coalesce(new.city, '')) > 60 then raise exception 'Nom de ville trop long'; end if;
  return new;
end $$;
create trigger profile_guard before update of full_name, phone, city on public.profiles for each row execute function public.profile_guard();

create or replace function public.sec_rename(p_profile uuid, p_name text, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
declare v_old text; v_new text := trim(coalesce(p_name, ''));
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if length(v_new) not between 2 and 80 then raise exception 'Nom complet de 2 à 80 caractères'; end if;
  if coalesce(trim(p_reason), '') = '' then raise exception 'Motif obligatoire'; end if;
  select full_name into v_old from public.profiles where id = p_profile for update;
  if not found then raise exception 'Compte introuvable'; end if;
  perform set_config('transvia.rename', 'on', true);
  update public.profiles set full_name = v_new where id = p_profile;
  perform set_config('transvia.rename', '', true);
  perform public.notif_send(p_profile, 'compte', 'Votre nom a été corrigé par l''équipe', v_new, '/compte');
  perform public.log_admin('nom changé : ' || coalesce(v_old, '') || ' → ' || v_new, p_profile, p_reason);
end $$;

-- ========================= VISITEURS : RIEN DE TROP =========================
-- Les règles bloquaient déjà tout ; on retire aussi le droit de lire ces tables. Restent les données publiques : distances, rôles, transports publics.
do $$
declare t record;
begin
  for t in select c.oid::regclass as tbl from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v') and c.relname not in ('carpool_routes', 'role_catalog', 'tp_alerts', 'tp_lines', 'tp_operators', 'tp_stops') loop
    execute format('revoke all on %s from anon', t.tbl);
  end loop;
end $$;

-- ========================= RÈGLES DE LECTURE : UN SEUL CALCUL PAR REQUÊTE =========================
do $$
declare p record; q text; w text; r text := '(?<!SELECT )(auth\.uid|is_staff|is_moderator|bus_my_company)\(\)';
begin
  for p in select schemaname, tablename, policyname, qual, with_check from pg_policies where schemaname = 'public' loop
    q := regexp_replace(p.qual, r, '(select \1())', 'g'); w := regexp_replace(p.with_check, r, '(select \1())', 'g');
    if q is distinct from p.qual or w is distinct from p.with_check then
      execute format('alter policy %I on public.%I', p.policyname, p.tablename) || coalesce(' using (' || q || ')', '') || coalesce(' with check (' || w || ')', '');
    end if;
  end loop;
end $$;

-- ========================= RECHERCHES PLUS RAPIDES =========================
create index if not exists bus_departures_company_idx on public.bus_departures (company_id, departs_at);
create index if not exists bus_departures_vehicle_idx on public.bus_departures (vehicle_id);
create index if not exists bus_departures_driver_idx on public.bus_departures (driver_id) where driver_id is not null;
create index if not exists bus_vehicles_company_idx on public.bus_vehicles (company_id);
create index if not exists bus_drivers_profile_idx on public.bus_drivers (profile_id);
create index if not exists bus_queue_tickets_profile_idx on public.bus_queue_tickets (profile_id) where profile_id is not null;
create index if not exists vtc_vehicles_owner_idx on public.vtc_vehicles (owner_id);
create index if not exists vtc_rides_fleet_idx on public.vtc_rides (fleet_id) where fleet_id is not null;
create index if not exists vtc_drops_ride_idx on public.vtc_drops (ride_id);
create index if not exists vtc_lost_passenger_idx on public.vtc_lost_items (passenger_id);
create index if not exists vtc_lost_driver_idx on public.vtc_lost_items (driver_id);
create index if not exists vtc_messages_driver_idx on public.vtc_messages (driver_id);
create index if not exists carpool_trips_vehicle_idx on public.carpool_trips (vehicle_id);
create index if not exists carpool_trips_circle_idx on public.carpool_trips (circle_id) where circle_id is not null;
create index if not exists colis_claims_claimant_idx on public.colis_claims (claimant_id);
create index if not exists colis_parcels_holder_idx on public.colis_parcels (holder_id) where holder_id is not null;
create index if not exists colis_replies_profile_idx on public.colis_claim_replies (profile_id);
create index if not exists fret_offers_truck_idx on public.fret_offers (truck_id);
create index if not exists fret_drops_mission_idx on public.fret_drops (mission_id);
create index if not exists tp_passes_line_idx on public.tp_passes (line_id);
create index if not exists sec_incidents_reporter_idx on public.sec_incidents (reporter_id);
create index if not exists profile_roles_role_idx on public.profile_roles (role, status);

-- ========================= DROITS =========================
revoke all on function public.profile_guard() from public, anon, authenticated;
revoke all on function public.sec_rename(uuid, text, text) from public, anon, authenticated;
grant execute on function public.sec_rename(uuid, text, text) to authenticated;
