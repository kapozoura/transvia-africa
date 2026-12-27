-- Lot 34 : indice de confiance et badges, voyages avec un changement, chiffres par pays.

-- ========================= CONFIANCE =========================
-- Calcul interne pour un conducteur (covoiturage) ou un chauffeur (vtc), sur les 12 derniers mois. Rien n'est stocké : tout vient des trajets réels.
create or replace function public.trust_facts(p_driver uuid, p_service text)
returns table (done int, dropped int, incidents int, stars numeric, ratings int, verified boolean, score int, badges text[])
language sql stable security definer set search_path = public as $$
  with f as (
    select
      case when p_service = 'vtc' then (select count(*)::int from public.vtc_rides where driver_id = p_driver and status = 'terminee' and created_at > now() - interval '12 months')
           else (select count(*)::int from public.carpool_trips where driver_id = p_driver and status = 'termine' and departs_at > now() - interval '12 months') end as done,
      -- désistement : seulement quand un client avait déjà réservé
      case when p_service = 'vtc' then (select count(*)::int from public.vtc_drops where driver_id = p_driver and created_at > now() - interval '12 months') + (select count(*)::int from public.vtc_rides r where r.driver_id = p_driver and r.status = 'annulee_chauffeur' and r.created_at > now() - interval '12 months' and not exists (select 1 from public.vtc_drops x where x.ride_id = r.id and x.driver_id = p_driver))
           else (select count(*)::int from public.carpool_trips t where t.driver_id = p_driver and t.status = 'annule' and t.departs_at > now() - interval '12 months' and exists (select 1 from public.carpool_bookings b where b.trip_id = t.id and b.status = 'annulee_conducteur')) end as dropped,
      (select count(*)::int from public.sec_incidents i where i.target_id = p_driver and i.by_passenger and i.service = p_service and i.status = 'confirme' and i.decided_at > now() - interval '6 months') as incidents,
      case when p_service = 'vtc' then (select round(avg(rating), 1) from public.vtc_rides where driver_id = p_driver and rating is not null) else (select round(avg(r.stars), 1) from public.sec_ratings r where r.target_id = p_driver and r.as_driver) end as stars,
      case when p_service = 'vtc' then (select count(rating)::int from public.vtc_rides where driver_id = p_driver) else (select count(*)::int from public.sec_ratings r where r.target_id = p_driver and r.as_driver) end as ratings,
      coalesce((select id_verified from public.profiles where id = p_driver), false) as verified)
  select f.done, f.dropped, f.incidents, f.stars, f.ratings, f.verified,
    -- pas d'indice avant 3 trajets : le conducteur est « nouveau »
    case when f.done >= 3 then greatest(0, least(100, round(coalesce(f.stars, 4) * 10 + 30.0 * f.done / (f.done + f.dropped) + case when f.verified then 10 else 0 end + least(10, f.done / 2.0) - 15 * f.incidents)))::int end,
    array_remove(array[
      case when f.done < 3 then 'nouveau' end,
      case when f.done >= 20 and f.verified then 'experimente' end,
      case when f.done >= 5 and f.dropped = 0 then 'fiable' end,
      case when f.ratings >= 5 and f.stars >= 4.5 and f.incidents = 0 then 'bien_note' end], null)
  from f $$;

-- Pour les clients : l'indice et les badges, jamais le détail des signalements.
create or replace function public.trust_trips(p_trips uuid[]) returns table (trip_id uuid, score int, badges text[])
language sql stable security definer set search_path = public as $$
  with t as (select id, driver_id from public.carpool_trips where id = any (p_trips[1:100]) and auth.uid() is not null and public.carpool_can_see(id)),
       d as (select x.driver_id, f.score, f.badges from (select distinct driver_id from t) x cross join lateral public.trust_facts(x.driver_id, 'covoiturage') f)
  select t.id, d.score, d.badges from t join d using (driver_id) $$;
create or replace function public.trust_rides(p_rides uuid[]) returns table (ride_id uuid, score int, badges text[])
language sql stable security definer set search_path = public as $$
  select r.id, f.score, f.badges from public.vtc_rides r cross join lateral public.trust_facts(r.driver_id, 'vtc') f
  where r.id = any (p_rides[1:20]) and r.passenger_id = auth.uid() and r.driver_id is not null $$;
-- Pour le chauffeur lui-même : tout le détail, pour qu'il comprenne son indice.
create or replace function public.trust_mine(p_service text) returns table (done int, dropped int, incidents int, stars numeric, ratings int, verified boolean, score int, badges text[])
language sql stable security definer set search_path = public as $$
  select * from public.trust_facts(auth.uid(), p_service) where auth.uid() is not null and p_service in ('covoiturage', 'vtc') $$;

-- ========================= VOYAGES AVEC UN CHANGEMENT =========================
-- Deux trajets réservés séparément, avec 1 h à 6 h entre l'arrivée et le départ suivant. Ouvert aux visiteurs : aucun nom de personne.
create or replace function public.vis_combo(p_from text, p_to text, p_day date default null)
returns table (via text, s1 text, id1 uuid, company1 text, dep1 timestamptz, arr1 timestamptz, price1 int, s2 text, id2 uuid, company2 text, dep2 timestamptz, arr2 timestamptz, price2 int, wait_min int, total_fcfa int)
language sql stable security definer set search_path = public as $$
  with legs as materialized (
    select 'autocar'::text s, d.id, c.name company, d.origin a, d.destination b, d.departs_at + make_interval(mins => d.delay_min) dep, d.arrives_at + make_interval(mins => d.delay_min) arr, d.price_fcfa price
    from public.bus_departures d join public.bus_companies c on c.id = d.company_id join public.profiles p on p.id = c.owner_id and p.status = 'actif'
    where d.status = 'programme' and d.sales_open and d.departs_at > now() and d.departs_at < now() + interval '30 days' and (d.origin = p_from or d.destination = p_to) and public.city_open(d.origin) and public.city_open(d.destination) and public.bus_seats_left(d.id) > 0
      and not exists (select 1 from public.profile_roles r where r.profile_id = c.owner_id and r.role = 'compagnie' and r.status = 'suspendu')
    union all
    select 'covoiturage', t.id, null, x.path[i], x.path[j], t.departs_at + make_interval(mins => public.carpool_path_km(x.path, 1, i)), t.departs_at + make_interval(mins => public.carpool_path_km(x.path, 1, j)), public.carpool_part_price(t.price_fcfa, x.path, i, j)
    from public.carpool_trips t join public.profiles p on p.id = t.driver_id and p.status = 'actif' join public.profile_roles r on r.profile_id = t.driver_id and r.role = 'conducteur_covoiturage' and r.status = 'actif'
    cross join lateral (select public.carpool_path(t) path) x cross join lateral generate_series(1, cardinality(x.path) - 1) i cross join lateral generate_series(i + 1, cardinality(x.path)) j
    where t.status = 'ouvert' and t.departs_at > now() and t.departs_at < now() + interval '30 days' and not t.women_only and t.circle_id is null and (x.path[i] = p_from or x.path[j] = p_to) and public.city_open(x.path[i]) and public.city_open(x.path[j]) and public.carpool_seats_between(t.id, i, j) > 0)
  select x.b, x.s, x.id, x.company, x.dep, x.arr, x.price, y.s, y.id, y.company, y.dep, y.arr, y.price, (extract(epoch from y.dep - x.arr) / 60)::int, x.price + y.price
  from legs x join legs y on y.a = x.b and y.id <> x.id and y.dep between x.arr + interval '1 hour' and x.arr + interval '6 hours'
  where p_from <> p_to and x.a = p_from and y.b = p_to and x.b <> p_to and x.dep > now() + interval '30 minutes' and (p_day is null or (x.dep at time zone 'Africa/Abidjan')::date = p_day)
    and not exists (select 1 from public.service_closures k where k.service in (x.s, y.s) and (k.until is null or k.until > now()))
  order by y.arr, x.dep desc limit 10 $$;

-- ========================= CHIFFRES PAR PAYS =========================
-- Le pays est celui du départ (ou du véhicule loué). VTC et transports publics : Côte d'Ivoire.
create or replace function public.pil_countries(p_from date, p_to date)
returns table (code text, name text, open boolean, accounts int, partners int, orders int, volume_fcfa bigint, margin_fcfa bigint, cancelled int, services jsonb)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_period(p_from, p_to);
  return query
  with o as materialized (
    select coalesce(case when f.service in ('vtc', 'transports') then 'CI' when f.service = 'location' then (select public.city_country(v.city) from public.rental_bookings b join public.rental_vehicles v on v.id = b.vehicle_id where b.id = f.id) else public.city_country(split_part(f.route, ' → ', 1)) end, 'CI') as c, f.*
    from public.fin_ops f where public.pil_day(f.paid_at) between p_from and p_to or public.pil_day(f.closed_at) between p_from and p_to),
  s as (select o.c, o.service as sv, count(*) filter (where public.pil_day(o.paid_at) between p_from and p_to)::int n, coalesce(sum(o.paid) filter (where public.pil_day(o.paid_at) between p_from and p_to), 0)::bigint vol,
          coalesce(sum(o.margin) filter (where public.pil_day(o.closed_at) between p_from and p_to), 0)::bigint mar, count(*) filter (where o.state = 'annule' and public.pil_day(o.closed_at) between p_from and p_to)::int can from o group by 1, 2)
  select k.code, k.name, k.open,
    (select count(*)::int from public.profiles p where public.city_country(p.city) = k.code),
    (select count(distinct r.profile_id)::int from public.profile_roles r join public.profiles p on p.id = r.profile_id where r.status = 'actif' and public.city_country(p.city) = k.code),
    coalesce((select sum(s.n)::int from s where s.c = k.code), 0), coalesce((select sum(s.vol)::bigint from s where s.c = k.code), 0), coalesce((select sum(s.mar)::bigint from s where s.c = k.code), 0), coalesce((select sum(s.can)::int from s where s.c = k.code), 0),
    coalesce((select jsonb_agg(jsonb_build_object('service', s.sv, 'orders', s.n, 'volume', s.vol) order by s.vol desc) from s where s.c = k.code and s.n > 0), '[]')
  from public.countries k order by 7 desc, k.open desc, k.name;
end $$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname as name from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('trust_facts', 'trust_trips', 'trust_rides', 'trust_mine', 'vis_combo', 'pil_countries') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.name <> 'trust_facts' then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.name = 'vis_combo' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
