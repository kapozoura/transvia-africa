-- Lot 21 — recherche sans compte et page « Mes voyages ».
-- Les fonctions vis_ sont ouvertes aux visiteurs : elles ne donnent que des horaires, des prix et des places, jamais le nom, le téléphone ou l'adresse d'une personne.

create or replace function public.vis_trips(p_from text, p_to text, p_day date default null)
returns table (service text, id uuid, company text, origin text, destination text, departs_at timestamptz, arrives_at timestamptz, price_fcfa int, seats_left int, verified boolean)
language sql stable security definer set search_path = public as $$
  (select 'autocar', d.id, c.name, d.origin, d.destination, d.departs_at, d.arrives_at, d.price_fcfa, public.bus_seats_left(d.id), true
   from public.bus_departures d join public.bus_companies c on c.id = d.company_id join public.profiles p on p.id = c.owner_id and p.status = 'actif'
   where d.status = 'programme' and d.sales_open and d.departs_at > now() and d.origin = p_from and d.destination = p_to and (p_day is null or (d.departs_at at time zone 'Africa/Abidjan')::date = p_day)
     and public.bus_seats_left(d.id) > 0 and not exists (select 1 from public.profile_roles r where r.profile_id = c.owner_id and r.role = 'compagnie' and r.status = 'suspendu')
   order by d.departs_at limit 30)
  union all
  (select 'covoiturage', t.id, null, p_from, p_to, t.departs_at + make_interval(mins => public.carpool_path_km(x.path, 1, x.a)), null, public.carpool_part_price(t.price_fcfa, x.path, x.a, x.b), s.n, p.id_verified
   from public.carpool_trips t join public.profiles p on p.id = t.driver_id and p.status = 'actif' join public.profile_roles r on r.profile_id = t.driver_id and r.role = 'conducteur_covoiturage' and r.status = 'actif'
   cross join lateral (select public.carpool_path(t) path, array_position(public.carpool_path(t), p_from) a, array_position(public.carpool_path(t), p_to) b) x
   cross join lateral (select case when x.a < x.b then public.carpool_seats_between(t.id, x.a, x.b) end n) s
   where t.status = 'ouvert' and t.departs_at > now() and x.a < x.b and s.n > 0 and not t.women_only and t.circle_id is null and (p_day is null or (t.departs_at at time zone 'Africa/Abidjan')::date = p_day)
   order by t.departs_at limit 30)
$$;
create or replace function public.vis_vtc(p_from text, p_to text) returns table (category text, price_fcfa int, distance_km numeric, minutes int)
language sql stable security definer set search_path = public as $$
  select c::text, public.vtc_price_km(k.km, c), k.km, public.vtc_minutes(k.km, 0) from (select public.vtc_trip_km(p_from, p_to, '{}') km) k, unnest(enum_range(null::vtc_category)) c
$$;
create or replace function public.vis_goods(p_from text, p_to text, p_kg numeric) returns table (service text, label text, km int, price_fcfa int)
language plpgsql stable security definer set search_path = public as $$
declare v_km int := public.carpool_distance(p_from, p_to);
begin
  if v_km is null then raise exception 'Liaison non disponible'; end if;
  if p_kg is null or p_kg <= 0 or p_kg > 60000 then raise exception 'Poids de 0,1 à 60 000 kg'; end if;
  if p_kg <= 30 then
    return query select 'colis', s::text, v_km, c.transport + c.insurance from unnest(enum_range(null::colis_service)) s
      cross join lateral public.colis_calc(v_km, p_kg, (case when p_kg <= 5 then 'petit' when p_kg <= 15 then 'moyen' else 'grand' end)::colis_size, s, (enum_range(null::colis_tier))[1]) c;
  elsif p_kg < 500 then raise exception 'Entre 30 et 500 kg : partagez en plusieurs colis de 30 kg au plus';
  else return query select 'fret', y::text, v_km, public.fret_price(v_km, ceil(p_kg)::int, y) from unnest(enum_range(null::fret_truck_type)) y;
  end if;
end;
$$;
create or replace function public.vis_rentals(p_city text, p_from date, p_to date) returns table (kind text, model text, area text, price_day_fcfa int, deposit_fcfa int, self_drive boolean, driver_fee_day_fcfa int)
language plpgsql stable security definer set search_path = public as $$
begin
  if p_from is null or p_to is null or p_from < public.rental_today() or p_to < p_from or p_to - p_from >= 30 then raise exception 'Dates invalides (30 jours au plus)'; end if;
  return query select v.kind::text, v.model, v.area, v.price_day_fcfa, v.deposit_fcfa, v.self_drive, v.driver_fee_day_fcfa from public.rental_vehicles v
  where v.status = 'publiee' and v.available and v.city = p_city and not public.rental_is_busy(v.id, p_from, p_to) and public.doc_blocked(v.owner_id, 'vehicule', v.id::text) is null
    and exists (select 1 from public.profile_roles r join public.profiles p on p.id = r.profile_id where r.profile_id = v.owner_id and r.role = 'loueur' and r.status = 'actif' and p.status = 'actif')
  order by v.price_day_fcfa limit 30;
end;
$$;

-- Tous mes voyages, envois et locations sur une seule page. at : moment du départ (ou dernier jour pour un titre de transport).
create or replace function public.vis_my() returns table (service text, id uuid, route text, at timestamptz, state text, paid_fcfa bigint, refunded_fcfa bigint)
language sql stable security definer set search_path = public as $$
  select * from (
    select o.service, o.id, o.route, case o.service
        when 'covoiturage' then (select t.departs_at from public.carpool_bookings b join public.carpool_trips t on t.id = b.trip_id where b.id = o.id)
        when 'autocar' then (select d.departs_at from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id where b.id = o.id)
        when 'vtc' then (select coalesce(r.scheduled_at, r.created_at) from public.vtc_rides r where r.id = o.id)
        when 'colis' then (select d.departs_at from public.colis_parcels c join public.bus_departures d on d.id = c.departure_id where c.id = o.id)
        when 'location' then (select b.start_date::timestamptz from public.rental_bookings b where b.id = o.id)
        else (select p.valid_until::timestamptz from public.tp_passes p where p.id = o.id) end as at,
      -- un ticket ou un pass encore valable reste « en cours », même déjà versé à l'opérateur
      case when o.service = 'transports' and exists (select 1 from public.tp_passes p where p.id = o.id and p.status = 'valide' and p.valid_until >= public.tp_today()) then 'en_cours' else o.state end as state, o.paid::bigint, o.refunded::bigint
    from public.fin_ops o where o.payer_id = auth.uid() and o.service <> 'fret'
    union all
    select 'fret', m.id, m.origin || ' → ' || m.destination, m.pickup_date::timestamptz, case when m.held or m.status in ('disponible', 'acceptee', 'en_cours') then 'en_cours' when m.status = 'livree' then 'termine' else 'annule' end,
      case when m.paid then m.price_fcfa else 0 end::bigint, m.refunded_fcfa::bigint from public.fret_missions m where m.shipper_id = auth.uid()) x
  order by (x.state = 'en_cours') desc, case when x.state = 'en_cours' then x.at end, x.at desc limit 60
$$;

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'vis\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig); execute format('grant execute on function %s to authenticated', f.sig);
    if f.proname <> 'vis_my' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
