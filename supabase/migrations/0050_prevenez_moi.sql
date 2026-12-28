-- Lot 48 — « Prévenez-moi » : la personne est prévenue quand un départ ou un véhicule à louer correspond à sa recherche.
-- La vérification tourne avec les tâches automatiques, toutes les 5 minutes : une place qui se libère compte aussi.

create table public.trip_wishes (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('trajet', 'location')),
  origin text not null references public.cities(name),
  destination text references public.cities(name),
  day date,
  day_end date,
  seen uuid[] not null default '{}',
  told_at timestamptz,
  checked_at timestamptz not null default now(),
  until date not null,
  created_at timestamptz not null default now(),
  check ((kind = 'trajet' and destination is not null and destination <> origin and day_end is null) or (kind = 'location' and destination is null and day is not null and day_end >= day))
);
create index trip_wishes_profile_idx on public.trip_wishes (profile_id);
create index trip_wishes_check_idx on public.trip_wishes (until, checked_at);

-- Offres du moment, sans celles de la personne elle-même. Mêmes règles que la recherche publique.
create or replace function public.wish_matches(w public.trip_wishes) returns table (id uuid, at timestamptz)
language sql stable security definer set search_path = public as $$
  select t.id, t.departs_at from public.vis_trips(w.origin, w.destination, w.day) t where w.kind = 'trajet'
    and not exists (select 1 from public.carpool_trips c where c.id = t.id and c.driver_id = w.profile_id)
    and not exists (select 1 from public.bus_departures d join public.bus_companies b on b.id = d.company_id where d.id = t.id and b.owner_id = w.profile_id)
  union all
  select v.id, null::timestamptz from public.rental_vehicles v where w.kind = 'location' and v.status = 'publiee' and v.available and v.city = w.origin and v.owner_id <> w.profile_id and public.city_open(w.origin)
    and not public.rental_is_busy(v.id, w.day, w.day_end) and public.doc_blocked(v.owner_id, 'vehicule', v.id::text) is null
    and exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id where r.profile_id = v.owner_id and r.role = 'loueur' and r.status = 'actif' and p.status = 'actif')
$$;

create or replace function public.wish_save(p_kind text, p_from text, p_to text default null, p_day date default null, p_end date default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare w public.trip_wishes; v_today date := (now() at time zone 'Africa/Abidjan')::date; v_rent boolean := p_kind = 'location';
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if p_kind is null or p_kind not in ('trajet', 'location') then raise exception 'Recherche inconnue'; end if;
  if not public.city_open(p_from) or (not v_rent and not public.city_open(p_to)) then raise exception 'Choisissez une ville de la liste'; end if;
  if not v_rent and p_from = p_to then raise exception 'Choisissez deux villes différentes'; end if;
  if (v_rent and (p_day is null or p_end is null or p_end < p_day or p_end - p_day >= 30)) or (p_day is not null and (p_day < v_today or p_day > v_today + 180)) then raise exception 'Choisissez une date dans les 6 mois'; end if;
  perform pg_advisory_xact_lock(hashtext('wish' || auth.uid()));
  select * into w from public.trip_wishes where profile_id = auth.uid() and until >= v_today and kind = p_kind and origin = p_from and destination is not distinct from case when v_rent then null else p_to end and day is not distinct from p_day and day_end is not distinct from case when v_rent then p_end end;
  if found then return w.id; end if;
  if (select count(*) from public.trip_wishes where profile_id = auth.uid() and until >= v_today) >= 10 then raise exception '10 recherches au plus : retirez-en une'; end if;
  insert into public.trip_wishes (profile_id, kind, origin, destination, day, day_end, until) values (auth.uid(), p_kind, p_from, case when not v_rent then p_to end, p_day, case when v_rent then p_end end, coalesce(case when v_rent then p_end end, p_day, v_today + 60)) returning * into w;
  -- Ce qui existe déjà est sous les yeux de la personne : on ne prévient que pour la suite.
  update public.trip_wishes set seen = coalesce((select array_agg(m.id) from public.wish_matches(w) m), '{}') where id = w.id;
  return w.id;
end;
$$;

create or replace function public.wish_remove(p_id uuid) returns void
language sql security definer set search_path = public as $$ delete from public.trip_wishes where id = p_id and profile_id = auth.uid() $$;

create or replace function public.wish_mine() returns table (id uuid, kind text, origin text, destination text, day date, day_end date, until date, told_at timestamptz, matches int)
language sql stable security definer set search_path = public as $$
  select w.id, w.kind, w.origin, w.destination, w.day, w.day_end, w.until, w.told_at, (select count(*)::int from public.wish_matches(w))
  from public.trip_wishes w where w.profile_id = auth.uid() and w.until >= (now() at time zone 'Africa/Abidjan')::date order by w.created_at desc
$$;

-- Une alerte par recherche et par 20 heures au plus, seulement s'il y a du nouveau.
create or replace function public.wish_sweep() returns int
language plpgsql security definer set search_path = public as $$
declare w public.trip_wishes; v_ids uuid[]; v_new uuid[]; v_at timestamptz; n int := 0; v_today date := (now() at time zone 'Africa/Abidjan')::date;
begin
  if coalesce(current_setting('transvia.tick', true), '') <> 'on' then raise exception 'Réservé aux tâches automatiques'; end if;
  delete from public.trip_wishes where created_at < now() - interval '90 days' and until < v_today;
  for w in select x.* from public.trip_wishes x join public.profiles p on p.id = x.profile_id and p.status = 'actif' where x.until >= v_today and (x.told_at is null or x.told_at < now() - interval '20 hours') order by x.checked_at limit 300 for update of x skip locked loop
    select array_agg(m.id order by m.at), array_agg(m.id order by m.at) filter (where m.id <> all(w.seen)), min(m.at) filter (where m.id <> all(w.seen)) into v_ids, v_new, v_at from public.wish_matches(w) m;
    if v_new is null then update public.trip_wishes set checked_at = now() where id = w.id; continue; end if;
    update public.trip_wishes set checked_at = now(), told_at = now(), seen = v_ids where id = w.id;
    perform public.notif_send(w.profile_id, 'offres:' || w.id, case w.kind when 'trajet' then 'Un départ correspond à votre recherche' else 'Un véhicule à louer correspond à votre recherche' end,
      case w.kind when 'trajet' then w.origin || ' → ' || w.destination || ', ' || public.notif_at(v_at) else w.origin || ', du ' || to_char(w.day, 'DD/MM') || ' au ' || to_char(w.day_end, 'DD/MM') end, '/prevenez-moi');
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- Pour l'équipe : trajets les plus attendus, sans aucun nom.
create or replace function public.wish_demand() returns table (kind text, origin text, destination text, waiting int, asked_30d int, offers int)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['admin', 'croissance', 'fondateur']);
  return query select g.kind, g.origin, g.destination, g.a, g.b,
    case g.kind when 'trajet' then (select count(*)::int from public.vis_trips(g.origin, g.destination, null)) else (select count(*)::int from public.rental_vehicles v where v.city = g.origin and v.status = 'publiee' and v.available) end
  from (select w.kind, w.origin, w.destination, (count(distinct w.profile_id) filter (where w.until >= (now() at time zone 'Africa/Abidjan')::date))::int a, (count(distinct w.profile_id) filter (where w.created_at > now() - interval '30 days'))::int b
        from public.trip_wishes w group by 1, 2, 3 order by 4 desc, 5 desc, 2, 3 limit 20) g;
end;
$$;

create or replace function public.sys_tick() returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; n int; v jsonb := '{}';
begin
  perform set_config('transvia.tick', 'on', true);
  foreach f in array array['bus_remind', 'vtc_sweep', 'carpool_release', 'fret_sweep', 'rental_sweep', 'tp_sweep', 'vtc_series_run', 'maint_remind', 'colis_unkeep', 'svc_sweep', 'corp_invoice_run', 'bus_guarantee_run', 'wish_sweep'] loop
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

alter table public.trip_wishes enable row level security;
revoke all on public.trip_wishes from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('wish_matches', 'wish_save', 'wish_remove', 'wish_mine', 'wish_sweep', 'wish_demand') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('wish_matches', 'wish_sweep') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
