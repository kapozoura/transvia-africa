-- Lot 22 — autocar (sièges gardés pendant le choix, notes, rappels), photos de location, envoi de plusieurs colis, tâches automatiques toutes les 5 minutes.
-- Hypothèses à valider : sièges gardés 10 minutes ; note possible 30 jours après l'arrivée ; 6 photos par annonce et 12 par location ; 5 colis par envoi.

-- ========================= TÂCHES AUTOMATIQUES =========================
-- Jusqu'ici, les remboursements et paiements automatiques attendaient l'ouverture d'une page. Une tâche planifiée les lance maintenant.
create or replace function public.sys_on() returns boolean language sql stable set search_path = public as $$ select coalesce(current_setting('transvia.tick', true), '') = 'on' $$;
do $$
declare f record; d text; n text;
begin
  for f in select p.oid, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('vtc_sweep', 'fret_sweep', 'rental_sweep', 'tp_sweep', 'carpool_release') loop
    d := pg_get_functiondef(f.oid);
    n := replace(d, 'if auth.uid() is null then raise', 'if auth.uid() is null and not public.sys_on() then raise');
    if n = d then raise exception 'Texte introuvable dans %', f.proname; end if;
    if f.proname = 'carpool_release' then
      if strpos(n, 'and auth.uid() in (t.driver_id, b.passenger_id)') = 0 then raise exception 'Filtre introuvable dans %', f.proname; end if;
      n := replace(n, 'and auth.uid() in (t.driver_id, b.passenger_id)', 'and (public.sys_on() or auth.uid() in (t.driver_id, b.passenger_id))');
    end if;
    execute n;
  end loop;
end $$;

-- ========================= AUTOCAR : SIÈGES GARDÉS =========================
create table public.bus_holds (
  departure_id uuid not null references public.bus_departures(id) on delete cascade,
  seat_no int not null,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  first_at timestamptz not null default now(),
  expires_at timestamptz not null,
  primary key (departure_id, seat_no)
);
create index bus_holds_profile_idx on public.bus_holds (profile_id);
-- Garde 1 à 4 sièges pendant 10 minutes. Changer de sièges ne prolonge pas le délai.
create or replace function public.bus_hold(p_departure uuid, p_seats int[]) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); d public.bus_departures; v_cap int; v_first timestamptz; s int;
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  select * into d from public.bus_departures where id = p_departure for update;
  if not found or d.status <> 'programme' or not d.sales_open or d.departs_at <= now() then raise exception 'Départ indisponible'; end if;
  if coalesce(cardinality(p_seats), 0) not between 1 and 4 or (select count(distinct x) from unnest(p_seats) x) <> cardinality(p_seats) then raise exception 'Choisissez de 1 à 4 sièges'; end if;
  select seats into v_cap from public.bus_vehicles where id = d.vehicle_id;
  delete from public.bus_holds where expires_at <= now() and departure_id = p_departure;
  foreach s in array p_seats loop
    if s is null or s < 1 or s > v_cap then raise exception 'Siège % invalide', s; end if;
    if exists (select 1 from public.bus_booking_seats where departure_id = p_departure and seat_no = s and active) or exists (select 1 from public.bus_holds where departure_id = p_departure and seat_no = s and profile_id <> v_uid) then
      raise exception 'Le siège % vient d''être pris : choisissez-en un autre', s; end if;
  end loop;
  select min(first_at) into v_first from public.bus_holds where profile_id = v_uid and departure_id = p_departure;
  delete from public.bus_holds where profile_id = v_uid;                                            -- une seule réservation en préparation à la fois
  v_first := coalesce(v_first, now());
  insert into public.bus_holds select p_departure, x, v_uid, v_first, v_first + interval '10 minutes' from unnest(p_seats) x;
  return v_first + interval '10 minutes';
end;
$$;
create or replace function public.bus_release_hold() returns void language sql security definer set search_path = public as $$ delete from public.bus_holds where profile_id = auth.uid() $$;
create or replace function public.bus_my_hold(p_departure uuid) returns table (seats int[], expires_at timestamptz)
language sql stable security definer set search_path = public as $$ select array_agg(h.seat_no order by h.seat_no), min(h.expires_at) from public.bus_holds h where h.profile_id = auth.uid() and h.departure_id = p_departure and h.expires_at > now() having count(*) > 0 $$;
create or replace function public.bus_taken_seats(p_departure uuid) returns integer[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(distinct x.n order by x.n), '{}') from (select seat_no n from public.bus_booking_seats where departure_id = p_departure and active
    union all select seat_no from public.bus_holds where departure_id = p_departure and profile_id <> auth.uid() and expires_at > now()) x where auth.uid() is not null
$$;
-- Règle appliquée à tout achat et à toute modification, quel que soit le chemin.
create or replace function public.bus_hold_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_who uuid;
begin
  if not new.active then return new; end if;
  select passenger_id into v_who from public.bus_bookings where id = new.booking_id;
  if exists (select 1 from public.bus_holds where departure_id = new.departure_id and seat_no = new.seat_no and profile_id <> v_who and expires_at > now()) then
    raise exception 'Le siège % est en cours de réservation par une autre personne', new.seat_no; end if;
  delete from public.bus_holds where departure_id = new.departure_id and (seat_no = new.seat_no or profile_id = v_who);
  return new;
end;
$$;
create trigger bus_hold_guard before insert or update of departure_id, seat_no, active on public.bus_booking_seats for each row execute function public.bus_hold_guard();

-- ========================= AUTOCAR : NOTES =========================
create table public.bus_ratings (
  booking_id uuid primary key references public.bus_bookings(id),
  company_id uuid not null references public.bus_companies(id),
  stars int not null check (stars between 1 and 5),
  comment text not null default '',
  reply text, replied_at timestamptz,
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);
create index bus_ratings_company_idx on public.bus_ratings (company_id, created_at);
create or replace function public.bus_text_check(p text) returns text
language plpgsql immutable set search_path = public as $$
declare v text := trim(coalesce(p, ''));
begin
  if length(v) > 300 then raise exception 'Message de 300 caractères au plus'; end if;
  if v ~* '(https?:|www\.|@)' or length(regexp_replace(v, '[^0-9]', '', 'g')) >= 8 then raise exception 'Pas de numéro, d''adresse ni de lien dans ce message'; end if;
  return v;
end;
$$;
create or replace function public.bus_rate(p_booking uuid, p_stars int, p_comment text default '') returns void
language plpgsql security definer set search_path = public as $$
declare d record; v text := public.bus_text_check(p_comment);
begin
  select b.status, x.arrives_at, x.company_id, x.origin || ' → ' || x.destination as route, c.owner_id into d from public.bus_bookings b join public.bus_departures x on x.id = b.departure_id join public.bus_companies c on c.id = x.company_id where b.id = p_booking and b.passenger_id = auth.uid();
  if not found then raise exception 'Billet introuvable'; end if;
  if d.status <> 'arrive' then raise exception 'Vous pourrez noter ce voyage après l''arrivée'; end if;
  if d.arrives_at < now() - interval '30 days' then raise exception 'La note est possible 30 jours après l''arrivée'; end if;
  if p_stars is null or p_stars not between 1 and 5 then raise exception 'Note de 1 à 5'; end if;
  insert into public.bus_ratings (booking_id, company_id, stars, comment) values (p_booking, d.company_id, p_stars, v);
  perform public.notif_send(d.owner_id, 'note-autocar:' || p_booking, 'Nouvelle note : ' || p_stars || ' sur 5', d.route || case when v = '' then '' else ' · ' || v end, '/autocar/compagnie');
exception when unique_violation then raise exception 'Vous avez déjà noté ce voyage';
end;
$$;
create or replace function public.bus_rating_reply(p_booking uuid, p_reply text) returns void
language plpgsql security definer set search_path = public as $$
declare v text := public.bus_text_check(p_reply); v_who uuid;
begin
  if v = '' then raise exception 'Écrivez votre réponse'; end if;
  update public.bus_ratings set reply = v, replied_at = now() where booking_id = p_booking and company_id = public.bus_my_company() and reply is null;
  if not found then raise exception 'Note introuvable ou déjà répondue'; end if;
  select passenger_id into v_who from public.bus_bookings where id = p_booking;
  perform public.notif_send(v_who, 'reponse-autocar:' || p_booking, 'La compagnie a répondu à votre note', v, '/autocar/billets/' || p_booking);
end;
$$;
create or replace function public.bus_rating_hide(p_booking uuid, p_hidden boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  update public.bus_ratings set hidden = coalesce(p_hidden, false) where booking_id = p_booking; if not found then raise exception 'Note introuvable'; end if;
  perform public.log_admin('commentaire autocar ' || case when p_hidden then 'masqué' else 'réaffiché' end, null, p_booking::text);
end;
$$;
-- Note de la compagnie d'un départ. Les commentaires sont montrés sans nom ; les étoiles d'un commentaire masqué comptent toujours.
create or replace function public.bus_ratings_public(p_departure uuid) returns table (average numeric, ratings int, comments jsonb)
language sql stable security definer set search_path = public as $$
  select round(avg(r.stars), 1), count(*)::int, coalesce((select jsonb_agg(jsonb_build_object('id', case when public.is_moderator() then x.booking_id end, 'stars', x.stars, 'comment', x.comment, 'reply', x.reply, 'at', x.created_at) order by x.created_at desc) from (
      select * from public.bus_ratings y where y.company_id = d.company_id and not y.hidden and y.comment <> '' order by y.created_at desc limit 5) x), '[]')
  from public.bus_departures d join public.bus_ratings r on r.company_id = d.company_id where d.id = p_departure and auth.uid() is not null group by d.company_id
$$;
create or replace function public.bus_my_rating(p_booking uuid) returns table (stars int, comment text, reply text)
language sql stable security definer set search_path = public as $$ select r.stars, r.comment, r.reply from public.bus_ratings r join public.bus_bookings b on b.id = r.booking_id where r.booking_id = p_booking and b.passenger_id = auth.uid() $$;
create or replace function public.bus_company_ratings() returns table (booking_id uuid, route text, departs_at timestamptz, stars int, comment text, reply text, hidden boolean, average numeric, ratings bigint)
language sql stable security definer set search_path = public as $$
  select r.booking_id, d.origin || ' → ' || d.destination, d.departs_at, r.stars, r.comment, r.reply, r.hidden, round(avg(r.stars) over (), 1), count(*) over () from public.bus_ratings r join public.bus_bookings b on b.id = r.booking_id join public.bus_departures d on d.id = b.departure_id
  where r.company_id = public.bus_my_company() order by (r.reply is null and r.comment <> '') desc, r.created_at desc limit 50
$$;

-- ========================= AUTOCAR : RAPPELS =========================
create table public.bus_reminders (booking_id uuid not null references public.bus_bookings(id) on delete cascade, kind int not null, created_at timestamptz not null default now(), primary key (booking_id, kind));      -- kind : minutes avant le départ
create or replace function public.bus_remind() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0; v_done boolean;
begin
  for r in select b.id, b.passenger_id, b.created_at, d.origin, d.destination, d.at, k.kind from public.bus_bookings b
      join lateral (select x.*, x.departs_at + make_interval(mins => x.delay_min) as at from public.bus_departures x where x.id = b.departure_id) d on d.status = 'programme' and d.at > now() and d.at <= now() + interval '24 hours'
      cross join lateral (select case when d.at <= now() + interval '30 minutes' then 30 when d.at <= now() + interval '2 hours' then 120 else 1440 end as kind) k
      where b.status = 'confirme' and not exists (select 1 from public.bus_reminders m where m.booking_id = b.id and m.kind = k.kind) limit 1000 loop
    insert into public.bus_reminders (booking_id, kind) values (r.id, r.kind) on conflict do nothing; v_done := found;
    if not v_done or r.created_at > r.at - make_interval(mins => r.kind) then continue; end if;      -- billet acheté après ce moment : pas de rappel inutile
    perform public.notif_send(r.passenger_id, 'rappel-autocar:' || r.id, case r.kind when 30 then 'Votre autocar part dans 30 minutes' when 120 then 'Votre autocar part dans 2 heures' else 'Votre autocar part dans 24 heures' end,
      r.origin || ' → ' || r.destination || ', ' || public.notif_at(r.at) || case when r.kind <= 120 then '. L''embarquement est ouvert : préparez votre QR code' else '' end, '/autocar/billets/' || r.id, true);
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- ========================= LOCATION : PHOTOS =========================
create table public.rental_photos (
  id uuid primary key default gen_random_uuid(),
  vehicle_id uuid not null references public.rental_vehicles(id),
  booking_id uuid references public.rental_bookings(id),            -- null : photo de l'annonce
  step text not null check (step in ('annonce', 'depart', 'retour')),
  path text not null unique,
  by_id uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  check ((step = 'annonce') = (booking_id is null))
);
create index rental_photos_vehicle_idx on public.rental_photos (vehicle_id, created_at); create index rental_photos_booking_idx on public.rental_photos (booking_id);
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('location', 'location', false, 5242880, array['image/jpeg', 'image/png', 'image/webp']);
-- 'annonce' pour le propriétaire du véhicule, 'location' pour les deux personnes d'une location en cours, null sinon.
create or replace function public.rental_photo_right(p_ref uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when not exists (select 1 from public.profiles where id = auth.uid() and status = 'actif') then null
    when exists (select 1 from public.rental_vehicles where id = p_ref and owner_id = auth.uid()) then 'annonce'
    when exists (select 1 from public.rental_bookings where id = p_ref and auth.uid() in (owner_id, renter_id) and status in ('acceptee', 'en_cours', 'litige')) then 'location' end
$$;
create or replace function public.rental_can_photo(p_name text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v text;
begin
  if p_name !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp)$' then return false; end if;
  v := public.rental_photo_right(split_part(p_name, '/', 1)::uuid);
  return v is not null and (select count(*) from storage.objects o where o.bucket_id = 'location' and split_part(o.name, '/', 1) = split_part(p_name, '/', 1)) < case v when 'annonce' then 30 else 12 end;
end;
$$;
create or replace function public.rental_can_see_photo(p_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and exists (select 1 from public.rental_photos f join public.rental_vehicles v on v.id = f.vehicle_id left join public.rental_bookings b on b.id = f.booking_id
    where f.path = p_name and (public.is_moderator() or v.owner_id = auth.uid() or b.renter_id = auth.uid() or (f.step = 'annonce' and (v.status = 'publiee' or exists (select 1 from public.rental_bookings k where k.vehicle_id = v.id and k.renter_id = auth.uid())))))
$$;
create policy rental_photo_upload on storage.objects for insert to authenticated with check (bucket_id = 'location' and (select public.rental_can_photo(name)));
create policy rental_photo_read on storage.objects for select to authenticated using (bucket_id = 'location' and (select public.rental_can_see_photo(name)));
create or replace function public.rental_photo_add(p_ref uuid, p_path text, p_step text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v text := public.rental_photo_right(p_ref); b public.rental_bookings; v_step text;
begin
  if v is null then raise exception 'Location introuvable, ou terminée'; end if;
  if split_part(coalesce(p_path, ''), '/', 1) <> p_ref::text or not exists (select 1 from storage.objects where bucket_id = 'location' and name = p_path) then raise exception 'Photo introuvable : recommencez l''envoi'; end if;
  if v = 'annonce' then
    perform 1 from public.rental_vehicles where id = p_ref for update;
    if (select count(*) from public.rental_photos where vehicle_id = p_ref and step = 'annonce') >= 6 then raise exception 'Six photos au maximum : retirez-en une d''abord'; end if;
    insert into public.rental_photos (vehicle_id, step, path, by_id) values (p_ref, 'annonce', p_path, auth.uid());
  else
    select * into b from public.rental_bookings where id = p_ref;
    v_step := case b.status when 'acceptee' then 'depart' when 'litige' then 'retour' else coalesce(p_step, 'retour') end;
    if v_step not in ('depart', 'retour') then raise exception 'Étape inconnue'; end if;
    insert into public.rental_photos (vehicle_id, booking_id, step, path, by_id) values (b.vehicle_id, p_ref, v_step, p_path, auth.uid());
  end if;
exception when unique_violation then raise exception 'Photo déjà enregistrée';
end;
$$;
-- Photos de plusieurs annonces ou locations en une fois. Les photos d'état des lieux ne s'effacent pas : elles servent de preuve.
create or replace function public.rental_photo_list(p_refs uuid[]) returns table (id uuid, ref uuid, place text, by_owner boolean, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select f.id, coalesce(f.booking_id, f.vehicle_id), f.step, f.by_id = v.owner_id, f.created_at from public.rental_photos f join public.rental_vehicles v on v.id = f.vehicle_id
  where ((f.booking_id is null and f.vehicle_id = any (p_refs)) or f.booking_id = any (p_refs)) and public.rental_can_see_photo(f.path) order by f.created_at limit 500
$$;
create or replace function public.rental_photo_path(p_photo uuid) returns text
language sql stable security definer set search_path = public as $$ select f.path from public.rental_photos f where f.id = p_photo and public.rental_can_see_photo(f.path) $$;
create or replace function public.rental_photo_remove(p_photo uuid) returns void
language plpgsql security definer set search_path = public as $$
declare v_owner uuid;
begin
  select v.owner_id into v_owner from public.rental_photos f join public.rental_vehicles v on v.id = f.vehicle_id where f.id = p_photo and f.step = 'annonce';
  if v_owner is null or not (v_owner = auth.uid() or public.is_moderator()) then raise exception 'Photo introuvable'; end if;
  delete from public.rental_photos where id = p_photo;
  if v_owner <> auth.uid() then
    perform public.log_admin('photo de location retirée', v_owner, p_photo::text);
    perform public.notif_send(v_owner, 'photo-location', 'Une photo de votre annonce a été retirée', 'Elle ne respecte pas les règles de Transvia', '/location/loueur');
  end if;
end;
$$;

-- ========================= COLIS : PLUSIEURS DANS UN ENVOI =========================
alter table public.colis_parcels add column group_id uuid;
grant select (group_id) on public.colis_parcels to authenticated;
create index colis_parcels_group_idx on public.colis_parcels (group_id) where group_id is not null;
-- Même départ, même destinataire, mêmes codes. Chaque colis garde sa référence, son étiquette, son prix et son suivi.
create or replace function public.colis_send_many(p_departure uuid, p_recipient_name text, p_recipient_phone text, p_items jsonb, p_service colis_service, p_tier colis_tier, p_forbidden_ack boolean, p_pickup jsonb default null, p_delivery jsonb default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_group uuid := gen_random_uuid(); v_ids uuid[] := '{}'; v_id uuid; i jsonb; k int := 0;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 5 then raise exception 'De 1 à 5 colis par envoi'; end if;
  for i in select * from jsonb_array_elements(p_items) loop
    k := k + 1;
    begin
      v_id := public.colis_send(p_departure, p_recipient_name, p_recipient_phone, (i->>'weight')::numeric, (i->>'size')::colis_size, p_service, p_tier, (i->>'declared')::int, p_forbidden_ack, p_pickup, p_delivery);
    exception when raise_exception then raise exception '%', case when jsonb_array_length(p_items) > 1 and sqlerrm !~ '^(Solde|Départ|Téléphone|Vous|Le dépôt|Compte)' then 'Colis ' || k || ' : ' || sqlerrm else sqlerrm end;
    end;
    v_ids := v_ids || v_id;
  end loop;
  if cardinality(v_ids) > 1 then
    update public.colis_parcels c set group_id = v_group, otp = f.otp, sender_code = f.sender_code from (select otp, sender_code from public.colis_parcels where id = v_ids[1]) f where c.id = any (v_ids);
  end if;
  return v_ids[1];
end;
$$;
create or replace function public.colis_quote_many(p_departure uuid, p_items jsonb, p_service colis_service, p_tier colis_tier) returns table (transport int, insurance int, total int)
language plpgsql stable security definer set search_path = public as $$
declare i jsonb; q record; k int := 0; a int := 0; b int := 0;
begin
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 5 then raise exception 'De 1 à 5 colis par envoi'; end if;
  for i in select * from jsonb_array_elements(p_items) loop
    k := k + 1;
    begin select * into q from public.colis_quote(p_departure, (i->>'weight')::numeric, (i->>'size')::colis_size, p_service, p_tier);
    exception when raise_exception then raise exception '%', case when jsonb_array_length(p_items) > 1 then 'Colis ' || k || ' : ' || sqlerrm else sqlerrm end; end;
    a := a + q.transport; b := b + q.insurance;
  end loop;
  return query select a, b, a + b;
end;
$$;
-- Un coursier qui prend un colis d'un envoi prend aussi les autres, dans la limite de sa capacité.
create or replace function public.colis_take_all(p_leg uuid) returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 1;
begin
  perform public.colis_take(p_leg);
  for r in select l.id from public.colis_legs l join public.colis_parcels c on c.id = l.parcel_id join public.colis_legs l0 on l0.id = p_leg join public.colis_parcels c0 on c0.id = l0.parcel_id
           where c0.group_id is not null and c.group_id = c0.group_id and l.kind = l0.kind and l.id <> p_leg and l.status = 'disponible' and l.city = l0.city and l.address = l0.address order by l.id loop
    begin perform public.colis_take(r.id); n := n + 1; exception when raise_exception then null; end;
  end loop;
  return n;
end;
$$;
-- Le compte entreprise et les codes promo connaissent l'envoi groupé.
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public.corp_run(text, jsonb)'::regprocedure);
  n := replace(d, E'begin\n  case p_service', E'begin\n  if p_service = ''colis'' and jsonb_typeof(a->''p_items'') = ''array'' then\n    perform public.colis_send_many((a->>''p_departure'')::uuid, a->>''p_recipient_name'', a->>''p_recipient_phone'', a->''p_items'', (a->>''p_service'')::colis_service, (a->>''p_tier'')::colis_tier, coalesce((a->>''p_forbidden_ack'')::boolean, false), nullif(a->''p_pickup'', ''null''), nullif(a->''p_delivery'', ''null''));\n    return;\n  end if;\n  case p_service');
  if n = d then raise exception 'corp_run : texte introuvable'; end if; execute n;
  d := pg_get_functiondef('public.corp_buy(uuid, text, jsonb, text, bigint)'::regprocedure);
  n := replace(d, ''' trajets)''', 'case p_service when ''colis'' then '' colis)'' else '' trajets)'' end'); if n = d then raise exception 'corp_buy : texte introuvable'; end if; execute n;
  d := pg_get_functiondef('public.adv_order(text, jsonb, text)'::regprocedure);
  n := replace(d, 'Un code promo s''''utilise pour un trajet à la fois', 'Un code promo s''''utilise pour un seul trajet ou un seul colis à la fois'); if n = d then raise exception 'adv_order : texte introuvable'; end if; execute n;
end $$;

-- ========================= TÂCHE PLANIFIÉE =========================
create or replace function public.sys_tick() returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; n int; v jsonb := '{}';
begin
  perform set_config('transvia.tick', 'on', true);
  foreach f in array array['bus_remind', 'vtc_sweep', 'carpool_release', 'fret_sweep', 'rental_sweep', 'tp_sweep'] loop
    begin execute format('select public.%I()', f) into n; v := v || jsonb_build_object(f, n);
    exception when others then v := v || jsonb_build_object(f, 'ERREUR ' || sqlerrm); raise warning 'sys_tick % : %', f, sqlerrm; end;                                  -- un service en panne n'arrête pas les autres
  end loop;
  delete from public.bus_holds where expires_at < now() - interval '1 hour';
  perform set_config('transvia.tick', '', true);
  return v;
end;
$$;
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    execute 'create extension if not exists pg_cron';
    execute $c$select cron.schedule('transvia-toutes-les-5-minutes', '*/5 * * * *', 'select public.sys_tick()')$c$;
    execute $c$select cron.schedule('transvia-menage', '17 3 * * *', 'delete from cron.job_run_details where end_time < now() - interval ''7 days''')$c$;
  end if;
end $$;

-- ========================= DROITS =========================
alter table public.bus_holds enable row level security; alter table public.bus_ratings enable row level security; alter table public.bus_reminders enable row level security; alter table public.rental_photos enable row level security;
revoke all on public.bus_holds, public.bus_ratings, public.bus_reminders, public.rental_photos from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'sys\_%' or p.proname like 'rental\_photo\_%' or p.proname in ('bus_hold', 'bus_release_hold', 'bus_my_hold', 'bus_taken_seats', 'bus_hold_guard', 'bus_text_check', 'bus_rate',
      'bus_rating_reply', 'bus_rating_hide', 'bus_ratings_public', 'bus_my_rating', 'bus_company_ratings', 'bus_remind', 'rental_can_photo', 'rental_can_see_photo', 'colis_send_many', 'colis_quote_many', 'colis_take_all')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('sys_on', 'sys_tick', 'bus_hold_guard', 'bus_text_check', 'bus_remind', 'rental_photo_right') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
