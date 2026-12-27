-- Lot 29 — La compagnie compare ses chiffres à la moyenne des autres compagnies du réseau.
-- Rien n'est montré sous trois autres compagnies ayant roulé sur la période : on ne doit pas pouvoir deviner les chiffres d'une seule.
create or replace function public.bus_network_compare(p_days int default 30)
returns table (others int, trips int, fill numeric, on_time numeric, cancelled numeric, stars numeric, net_fill numeric, net_on_time numeric, net_cancelled numeric, net_stars numeric)
language sql stable security definer set search_path = public as $$
  with p as (select now() - make_interval(days => least(greatest(coalesce(p_days, 30), 7), 366)) as since, public.bus_my_company() as mine),
  d as (select x.company_id, x.status, x.delay_min, v.seats, (select count(*) from public.bus_booking_seats s where s.departure_id = x.id and s.active) as sold
        from public.bus_departures x join public.bus_vehicles v on v.id = x.vehicle_id, p where x.departs_at between p.since and now() and x.status in ('termine', 'annule')),
  r as (select b.company_id, avg(b.stars) as stars from public.bus_ratings b, p where b.created_at > p.since group by b.company_id),
  c as (select d.company_id, count(*) filter (where d.status = 'termine')::int as trips, 100.0 * sum(d.sold) filter (where d.status = 'termine') / nullif(sum(d.seats) filter (where d.status = 'termine'), 0) as fill,
          100.0 * count(*) filter (where d.status = 'termine' and d.delay_min <= 15) / nullif(count(*) filter (where d.status = 'termine'), 0) as on_time, 100.0 * count(*) filter (where d.status = 'annule') / count(*) as cancelled
        from d group by d.company_id),
  n as (select count(*)::int as others, avg(c.fill) as fill, avg(c.on_time) as on_time, avg(c.cancelled) as cancelled, case when count(r.stars) >= 3 then avg(r.stars) end as stars
        from c left join r using (company_id), p where c.company_id <> p.mine and c.trips > 0)
  select n.others, coalesce(m.trips, 0), round(m.fill), round(m.on_time), round(m.cancelled), round((select r.stars from r where r.company_id = p.mine), 1),
    case when n.others >= 3 then round(n.fill) end, case when n.others >= 3 then round(n.on_time) end, case when n.others >= 3 then round(n.cancelled) end, case when n.others >= 3 then round(n.stars, 1) end
  from p cross join n left join c m on m.company_id = p.mine where p.mine is not null
$$;
revoke all on function public.bus_network_compare(int) from public, anon, authenticated;
grant execute on function public.bus_network_compare(int) to authenticated;
