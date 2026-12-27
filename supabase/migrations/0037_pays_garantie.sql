-- Lot 31 — Autres pays, liaisons internationales en autocar, correspondance garantie VTC et autocar.
-- Hypothèses à valider : un pays reste fermé tant que le Fondateur ne l'ouvre pas ; à l'international, l'autocar seulement (ni colis,
-- ni fret, ni covoiturage) ; tout se paie en FCFA ; les distances des nouveaux pays sont des estimations, à vérifier avant l'ouverture ;
-- autocar raté à cause du VTC : le billet est rendu par Transvia, 100 000 FCFA au plus, et la compagnie garde sa part.

-- ========================= PAYS ET VILLES =========================
create table public.countries (
  code text primary key check (code ~ '^[A-Z]{2}$'),
  name text not null unique,
  open boolean not null default false, changed_at timestamptz, changed_by uuid references public.profiles(id),
  numbers jsonb not null default '{}'                  -- secours : urgences, police, gendarmerie, pompiers, medical
);
create table public.cities (name text primary key, country text not null references public.countries(code), rank int not null default 9);
insert into public.countries (code, name, open, numbers) values
  ('CI', 'Côte d''Ivoire', true, '{"police": "110", "pompiers": "180", "medical": "185"}'),
  ('SN', 'Sénégal', false, '{"urgences": "112", "police": "17", "pompiers": "18", "medical": "15"}'),
  ('ML', 'Mali', false, '{"police": "17", "pompiers": "18", "medical": "15"}'),
  ('BF', 'Burkina Faso', false, '{"police": "17", "pompiers": "18"}'),
  ('GH', 'Ghana', false, '{"urgences": "112", "police": "191", "pompiers": "192", "medical": "193"}'),
  ('GN', 'Guinée', false, '{"police": "117", "gendarmerie": "122", "pompiers": "18"}');
insert into public.cities (name, country, rank) values
  ('Abidjan', 'CI', 1), ('Bouaké', 'CI', 2), ('Korhogo', 'CI', 3), ('San Pédro', 'CI', 4), ('Yamoussoukro', 'CI', 5),
  ('Dakar', 'SN', 1), ('Saint-Louis', 'SN', 2), ('Thiès', 'SN', 3), ('Bamako', 'ML', 1), ('Ségou', 'ML', 2), ('Sikasso', 'ML', 3),
  ('Ouagadougou', 'BF', 1), ('Bobo-Dioulasso', 'BF', 2), ('Koudougou', 'BF', 3), ('Accra', 'GH', 1), ('Kumasi', 'GH', 2), ('Takoradi', 'GH', 3),
  ('Conakry', 'GN', 1), ('Kankan', 'GN', 2), ('Kindia', 'GN', 3);
insert into public.carpool_routes (city_a, city_b, distance_km) select least(a, b), greatest(a, b), km from (values
  ('Dakar', 'Thiès', 70), ('Dakar', 'Saint-Louis', 265), ('Thiès', 'Saint-Louis', 195), ('Bamako', 'Ségou', 235), ('Bamako', 'Sikasso', 375), ('Ségou', 'Sikasso', 330),
  ('Ouagadougou', 'Bobo-Dioulasso', 360), ('Ouagadougou', 'Koudougou', 100), ('Bobo-Dioulasso', 'Koudougou', 300), ('Accra', 'Kumasi', 250), ('Accra', 'Takoradi', 220), ('Kumasi', 'Takoradi', 240),
  ('Conakry', 'Kindia', 135), ('Conakry', 'Kankan', 650), ('Kindia', 'Kankan', 515)) x(a, b, km);
alter table public.carpool_routes add foreign key (city_a) references public.cities(name), add foreign key (city_b) references public.cities(name);
create or replace function public.city_country(p_city text) returns text language sql stable security definer set search_path = public as $$ select country from public.cities where name = p_city $$;
create or replace function public.city_open(p_city text) returns boolean
language sql stable security definer set search_path = public as $$ select coalesce((select c.open from public.cities v join public.countries c on c.code = v.country where v.name = p_city), false) $$;
-- Pays ouverts, leurs villes et leurs numéros de secours : lisible sans compte.
create or replace function public.vis_places() returns table (code text, country text, cities text[], numbers jsonb)
language sql stable security definer set search_path = public as $$
  select c.code, c.name, (select array_agg(v.name order by v.rank, v.name) from public.cities v where v.country = c.code), c.numbers from public.countries c where c.open order by c.code <> 'CI', c.name $$;

-- Aucune nouvelle activité dans un pays fermé. Ce qui est engagé continue jusqu'au bout.
create or replace function public.city_check(p_city text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if p_city is null or public.city_open(p_city) then return; end if;
  if public.city_country(p_city) is null then raise exception 'Ville non desservie'; end if;
  raise exception 'Transvia n''est pas ouvert dans ce pays pour le moment : %', (select name from public.countries where code = public.city_country(p_city));
end;
$$;
create or replace function public.city_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare i int;
begin
  for i in 0 .. tg_nargs - 1 loop perform public.city_check(to_jsonb(new)->>tg_argv[i]); end loop;
  return new;
end;
$$;
create or replace function public.city_guard_ref() returns trigger
language plpgsql security definer set search_path = public as $$
declare d public.bus_departures;
begin
  if tg_table_name = 'rental_bookings' then perform public.city_check((select city from public.rental_vehicles where id = new.vehicle_id)); return new; end if;
  select * into d from public.bus_departures where id = new.departure_id;
  if tg_table_name = 'colis_parcels' and d.intl then raise exception 'Les colis ne passent pas encore les frontières'; end if;
  perform public.city_check(d.origin); perform public.city_check(d.destination);
  return new;
end;
$$;
alter table public.bus_departures add column intl boolean not null default false, add column left_at timestamptz;
create or replace function public.bus_departure_mark() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.intl := public.city_country(new.origin) <> public.city_country(new.destination);
  if tg_op = 'UPDATE' and new.status = 'en_route' and old.status = 'programme' then new.left_at := now(); end if;
  return new;
end;
$$;
create trigger a_city_guard before insert on public.bus_departures for each row execute function public.city_guard('origin', 'destination');
create trigger b_mark before insert or update of status on public.bus_departures for each row execute function public.bus_departure_mark();
create trigger a_city_guard before insert on public.carpool_trips for each row execute function public.city_guard('origin', 'destination');
create trigger a_city_guard before insert on public.carpool_bookings for each row execute function public.city_guard('from_city', 'to_city');
create trigger a_city_guard before insert on public.fret_missions for each row execute function public.city_guard('origin', 'destination');
create trigger a_city_guard before insert on public.rental_vehicles for each row execute function public.city_guard('city');
create trigger a_city_guard before insert on public.bus_bookings for each row execute function public.city_guard_ref();
create trigger a_city_guard before insert on public.colis_parcels for each row execute function public.city_guard_ref();
create trigger a_city_guard before insert on public.rental_bookings for each row execute function public.city_guard_ref();
alter table public.colis_staff drop constraint colis_staff_city_check, add constraint colis_staff_city_fkey foreign key (city) references public.cities(name);
alter table public.bus_queues drop constraint bus_queues_city_check, add constraint bus_queues_city_fkey foreign key (city) references public.cities(name);
-- Liaison d'autocar : distance connue dans un pays, ou deux pays différents.
create or replace function public.bus_line_ok(p_a text, p_b text) returns boolean
language sql stable security definer set search_path = public as $$ select public.carpool_distance(p_a, p_b) is not null or public.city_country(p_a) <> public.city_country(p_b) $$;

-- ========================= FONDATEUR =========================
create or replace function public.country_list() returns table (code text, name text, open boolean, changed_at timestamptz, numbers jsonb, cities text[], routes jsonb, departures int)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.pil_check(array['fondateur']);
  return query select c.code, c.name, c.open, c.changed_at, c.numbers, (select array_agg(v.name order by v.rank) from public.cities v where v.country = c.code),
    (select jsonb_agg(jsonb_build_object('a', r.city_a, 'b', r.city_b, 'km', r.distance_km) order by r.distance_km) from public.carpool_routes r where public.city_country(r.city_a) = c.code),
    (select count(*)::int from public.bus_departures d where d.status = 'programme' and d.departs_at > now() and c.code in (public.city_country(d.origin), public.city_country(d.destination)))
  from public.countries c order by c.code <> 'CI', c.name;
end;
$$;
create or replace function public.country_set(p_code text, p_open boolean) returns text
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  perform public.pil_check(array['fondateur']);
  if p_open is null then raise exception 'Choisissez ouvrir ou fermer'; end if;
  if p_code = 'CI' then raise exception 'La Côte d''Ivoire reste toujours ouverte'; end if;
  update public.countries set open = p_open, changed_at = now(), changed_by = auth.uid() where code = p_code and open <> p_open returning name into v;
  if v is null then raise exception 'Rien à changer pour ce pays'; end if;
  perform public.log_admin(case when p_open then 'pays ouvert' else 'pays fermé' end, null, v);
  return v;
end;
$$;
create or replace function public.country_numbers(p_code text, p_numbers jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v jsonb; v_name text;
begin
  perform public.pil_check(array['fondateur']);
  select jsonb_object_agg(k, regexp_replace(n, '[ .-]', '', 'g')) into v from jsonb_each_text(coalesce(p_numbers, '{}')) x(k, n) where trim(coalesce(n, '')) <> '';
  if v is null or not v ?| array['urgences', 'police'] then raise exception 'Indiquez au moins un numéro d''urgence ou de police'; end if;
  if exists (select 1 from jsonb_each_text(v) x(k, n) where k not in ('urgences', 'police', 'gendarmerie', 'pompiers', 'medical') or n !~ '^\+?[0-9]{2,15}$') then raise exception 'Numéro de secours invalide'; end if;
  update public.countries set numbers = v where code = p_code returning name into v_name;
  if v_name is null then raise exception 'Pays inconnu'; end if;
  perform public.log_admin('numéros de secours modifiés', null, v_name || ' : ' || v::text);
end;
$$;
create or replace function public.country_distance(p_a text, p_b text, p_km int) returns void
language plpgsql security definer set search_path = public as $$
declare v_old int;
begin
  perform public.pil_check(array['fondateur']);
  if public.city_open(p_a) then raise exception 'Une distance se change seulement quand le pays est fermé : les prix en dépendent'; end if;
  if p_km is null or p_km not between 5 and 3000 then raise exception 'Distance de 5 à 3 000 km'; end if;
  select distance_km into v_old from public.carpool_routes where city_a = least(p_a, p_b) and city_b = greatest(p_a, p_b);
  if v_old is null then raise exception 'Liaison non disponible'; end if;
  update public.carpool_routes set distance_km = p_km where city_a = least(p_a, p_b) and city_b = greatest(p_a, p_b);
  perform public.log_admin('distance modifiée', null, p_a || ' ↔ ' || p_b || ' : ' || v_old || ' → ' || p_km || ' km');
end;
$$;

-- ========================= CORRESPONDANCE GARANTIE =========================
alter table public.vtc_rides add column arrived_at timestamptz, add column started_at timestamptz;
create or replace function public.vtc_mark() returns trigger language plpgsql set search_path = public as $$
begin
  if new.status = 'arrivee' then new.arrived_at := now(); elsif new.status = 'en_cours' then new.started_at := now(); end if;
  return new;
end;
$$;
create trigger b_mark before update of status on public.vtc_rides for each row when (new.status is distinct from old.status) execute function public.vtc_mark();
alter table public.bus_bookings add column guarantee_fcfa int check (guarantee_fcfa >= 0);        -- vide : pas examiné ; 0 : non couvert
-- Le VTC est-il en faute ? Le voyageur prêt à l'heure est couvert ; celui qui a fait attendre son chauffeur ne l'est pas.
create or replace function public.bus_guarantee_due(p_ride uuid, p_left timestamptz) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when r.status = 'annulee_chauffeur' then true                                                  -- désistement à moins de 45 minutes, ou jamais parti
    when r.status = 'acceptee' then r.launched                                                      -- en route, pas encore arrivé
    when r.status in ('arrivee', 'en_cours', 'terminee') and (r.status <> 'terminee' or r.ended_at > p_left - interval '5 minutes') then
      r.arrived_at > r.scheduled_at + interval '10 minutes' or r.started_at <= greatest(r.arrived_at, r.scheduled_at) + interval '10 minutes'
    else false end from public.vtc_rides r where r.id = p_ride $$;
create or replace function public.bus_guarantee_run() returns int
language plpgsql security definer set search_path = public as $$
declare r record; v int; n int := 0;
begin
  if not public.sys_on() then raise exception 'Réservé à la tâche automatique'; end if;
  for r in select b.*, d.origin, d.destination, public.bus_guarantee_due(x.ride_id, d.left_at) as due from public.bus_bookings b join public.bus_departures d on d.id = b.departure_id
      join lateral (select k.ride_id from public.bus_rides k join public.vtc_rides z on z.id = k.ride_id where k.booking_id = b.id and k.kind = 'aller' order by z.created_at desc limit 1) x on true
      where b.status in ('confirme', 'no_show') and b.guarantee_fcfa is null and d.status in ('en_route', 'termine') and d.left_at between now() - interval '2 days' and now() - interval '5 minutes' for update of b skip locked loop
    v := case when coalesce(r.due, false) then least(r.total_fcfa, 100000) else 0 end;
    if v = 0 then update public.bus_bookings set guarantee_fcfa = 0 where id = r.id; continue; end if;
    if r.status = 'confirme' then perform public.bus_settle(r.id, 0, 'no_show', false); end if;    -- la compagnie garde sa part : elle n'y est pour rien
    perform public.wallet_post(r.passenger_id, v, 'remboursement', 'Correspondance garantie — Autocar ' || r.origin || ' → ' || r.destination || ' (' || r.ref || ')', null);
    update public.bus_bookings set refunded_fcfa = v, guarantee_fcfa = v, updated_at = now() where id = r.id;
    perform public.notif_send(r.passenger_id, 'garantie:' || r.id, 'Correspondance garantie : ' || public.notif_fcfa(v) || ' rendus', 'Votre VTC vous a fait rater l''autocar ' || r.origin || ' → ' || r.destination || '. Choisissez un autre départ', '/autocar/billets/' || r.id, true);
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- Fonctions des lots précédents, corrigées sans être réécrites.
do $$
declare x record; d text; n text;
begin
  for x in select * from (values
    ('bus_publish_departure', 'if public.carpool_distance(p_origin, p_destination) is null then', 'if public.bus_line_ok(p_origin, p_destination) is not true then'),
    ('bus_search', 'and d.sales_open and d.departs_at > now()', 'and d.sales_open and d.departs_at > now() and public.city_open(d.origin) and public.city_open(d.destination)'),
    ('vis_trips', 'and d.sales_open and d.departs_at > now()', 'and d.sales_open and d.departs_at > now() and public.city_open(p_from) and public.city_open(p_to)'),
    ('vis_trips', 'where t.status = ''ouvert'' and t.departs_at > now()', 'where t.status = ''ouvert'' and t.departs_at > now() and public.city_open(p_from) and public.city_open(p_to)'),
    ('carpool_search', 'where t.status = ''ouvert'' and t.departs_at > now()', 'where t.status = ''ouvert'' and t.departs_at > now() and (p_trip is not null or public.city_open(t.origin))'),
    ('rental_search', 'and v.city = p_city', 'and v.city = p_city and public.city_open(p_city)'),
    ('vis_rentals', 'and v.city = p_city', 'and v.city = p_city and public.city_open(p_city)'),
    ('vis_goods', 'if v_km is null then', 'if v_km is null or not public.city_open(p_from) then'),
    ('fret_quote', 'if v_km is null then', 'if v_km is null or not public.city_open(p_origin) then'),
    ('colis_departures', 'where auth.uid() is not null and d.status = ''programme''', 'where auth.uid() is not null and not d.intl and public.city_open(d.origin) and d.status = ''programme'''),
    ('colis_quote', '  v_km := public.carpool_distance(d.origin, d.destination);', E'  if d.intl then raise exception ''Les colis ne passent pas encore les frontières''; end if;\n  v_km := public.carpool_distance(d.origin, d.destination);'),
    ('colis_create', 'if v_phone !~ ''^(\+225|00225)?[0-9]{10}$'' then raise exception ''Téléphone du destinataire invalide (10 chiffres)''', 'if v_phone !~ ''^([0-9]{10}|(\+|00)[0-9]{8,15})$'' then raise exception ''Téléphone du destinataire invalide : 10 chiffres, ou avec l''''indicatif du pays (+221…)'''),
    ('fret_create', 'if v_phone !~ ''^(\+225|00225)?[0-9]{10}$'' then raise exception ''Téléphone du destinataire invalide (10 chiffres)''', 'if v_phone !~ ''^([0-9]{10}|(\+|00)[0-9]{8,15})$'' then raise exception ''Téléphone du destinataire invalide : 10 chiffres, ou avec l''''indicatif du pays (+221…)'''),
    ('colis_courier_save', 'p_city not in (''Abidjan'', ''Bouaké'', ''Korhogo'', ''San Pédro'', ''Yamoussoukro'')', 'not public.city_open(p_city)'),
    ('colis_relay_save', 'p_city not in (''Abidjan'', ''Bouaké'', ''Korhogo'', ''San Pédro'', ''Yamoussoukro'')', 'not public.city_open(p_city)'),
    ('colis_staff_save', 'p_city not in (''Abidjan'', ''Bouaké'', ''Korhogo'', ''San Pédro'', ''Yamoussoukro'')', 'not public.city_open(p_city)'),
    ('queue_open', 'p_city not in (''Abidjan'', ''Bouaké'', ''Korhogo'', ''San Pédro'', ''Yamoussoukro'')', 'not public.city_open(p_city)'),
    ('bus_company_stats', 'coalesce(sum(refunded_fcfa), 0) from b', 'coalesce(sum(refunded_fcfa - coalesce(guarantee_fcfa, 0)), 0) from b'),
    ('sys_tick', '''corp_invoice_run''', '''corp_invoice_run'', ''bus_guarantee_run''')
  ) v(f, a, b) loop
    select pg_get_functiondef(p.oid) into strict d from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = x.f;
    n := replace(d, x.a, x.b);
    if n = d then raise exception 'Lot 31 : % n''a pas été corrigée', x.f; end if;
    execute n;
  end loop;
end $$;

-- ========================= DROITS =========================
alter table public.countries enable row level security; alter table public.cities enable row level security;
revoke all on public.countries, public.cities from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname as name from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in (
    'city_country', 'city_open', 'city_check', 'city_guard', 'city_guard_ref', 'bus_departure_mark', 'bus_line_ok', 'vis_places', 'country_list', 'country_set', 'country_numbers', 'country_distance', 'vtc_mark', 'bus_guarantee_due', 'bus_guarantee_run') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.name in ('vis_places', 'country_list', 'country_set', 'country_numbers', 'country_distance') then execute format('grant execute on function %s to authenticated', f.sig); end if;
    if f.name = 'vis_places' then execute format('grant execute on function %s to anon', f.sig); end if;
  end loop;
end $$;
