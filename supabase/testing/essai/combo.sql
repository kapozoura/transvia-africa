-- Départs d'essai qui donnent des voyages avec un changement par Abidjan (compagnies « (essai) »).
do $$
declare i int; c uuid; v uuid; dr uuid; day0 timestamptz := date_trunc('day', now());
begin
  for i in 1 .. 8 loop
    select b.id, b.owner_id into c, dr from public.bus_companies b where b.owner_id = ('e55a1000-0000-4000-8000-000002' || lpad((1 + i % 8)::text, 6, '0'))::uuid;
    if c is null then raise exception 'Jeu d''essai absent'; end if;
    select id into v from public.bus_vehicles where company_id = c and seats = 40;
    insert into public.bus_departures (company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa)
    values (c, v, case when i % 2 = 1 then (array['Bouaké','Yamoussoukro','San Pédro','Korhogo'])[(i + 1) / 2] else 'Abidjan' end, case when i % 2 = 1 then 'Abidjan' else (array['San Pédro','Korhogo','Bouaké','Yamoussoukro'])[i / 2] end,
      day0 + make_interval(days => 2 + (i - 1) / 2, hours => case when i % 2 = 1 then 6 else 14 end), day0 + make_interval(days => 2 + (i - 1) / 2, hours => case when i % 2 = 1 then 12 else 20 end), 6500);
  end loop;
end $$;
