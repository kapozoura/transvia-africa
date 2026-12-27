-- Lot 35 : messages entre client et chauffeur VTC, responsabilité dans une réclamation colis, taux de réponse en covoiturage.

-- ========================= MESSAGES VTC =========================
-- Une conversation appartient à une course ET à un chauffeur : si le chauffeur se désiste, le suivant ne lit rien de l'ancienne.
create table public.vtc_messages (
  id bigint generated always as identity primary key,
  ride_id uuid not null references public.vtc_rides(id),
  driver_id uuid not null references public.profiles(id),
  from_driver boolean not null,
  body text not null check (length(body) between 1 and 500),
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index vtc_messages_ride_idx on public.vtc_messages (ride_id, driver_id, id);
alter table public.vtc_messages enable row level security;
revoke all on public.vtc_messages from anon, authenticated;

-- Écrire : dès qu'un chauffeur a la course, et jusqu'à 24 h après la fin (objet oublié).
create or replace function public.vtc_can_write(r public.vtc_rides) returns boolean
language sql stable set search_path = public as $$
  select r.driver_id is not null and (r.status in ('acceptee', 'arrivee', 'en_cours') or (r.status = 'terminee' and coalesce(r.ended_at, r.updated_at) > now() - interval '24 hours')) $$;

create or replace function public.vtc_send(p_ride uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides; v_uid uuid := auth.uid(); v_driver boolean; v_body text := trim(coalesce(p_body, ''));
begin
  if v_uid is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.profiles where id = v_uid and status = 'actif') then raise exception 'Compte bloqué'; end if;
  select * into r from public.vtc_rides where id = p_ride;
  if not found or (v_uid <> r.passenger_id and v_uid is distinct from r.driver_id) then raise exception 'Course introuvable'; end if;
  if not public.vtc_can_write(r) then raise exception 'Cette conversation est fermée'; end if;
  v_driver := v_uid = r.driver_id;
  if length(v_body) not between 1 and 500 then raise exception 'Message de 1 à 500 caractères'; end if;
  if public.carpool_has_contact(v_body) then raise exception 'Pas de numéro, d''adresse e-mail ni de lien : écrivez-vous ici'; end if;
  if not v_driver and r.status in ('acceptee', 'arrivee') and regexp_replace(v_body, '[^0-9]', '', 'g') like '%' || r.pin || '%' then raise exception 'Ne donnez pas le code de prise en charge par message : dites-le au chauffeur une fois devant le véhicule'; end if;
  if (select count(*) from public.vtc_messages m join public.vtc_rides x on x.id = m.ride_id where m.created_at > now() - interval '1 hour' and ((m.from_driver and m.driver_id = v_uid) or (not m.from_driver and x.passenger_id = v_uid))) >= 40 then raise exception 'Trop de messages : réessayez dans une heure'; end if;
  insert into public.vtc_messages (ride_id, driver_id, from_driver, body) values (p_ride, r.driver_id, v_driver, v_body);
  perform public.notif_send(case when v_driver then r.passenger_id else r.driver_id end, 'message-vtc:' || p_ride, 'Message de ' || coalesce((select nullif(split_part(full_name, ' ', 1), '') from public.profiles where id = v_uid), 'VTC'), left(v_body, 100), '/vtc/messages/' || p_ride);
end $$;

-- Lire : les deux personnes ; l'équipe seulement si la course a été signalée.
create or replace function public.vtc_thread(p_ride uuid) returns table (id bigint, from_driver boolean, body text, created_at timestamptz, read_at timestamptz)
language plpgsql security definer set search_path = public as $$
declare r public.vtc_rides; v_uid uuid := auth.uid();
begin
  select * into r from public.vtc_rides x where x.id = p_ride;
  if v_uid is null or r.id is null or r.driver_id is null then return; end if;
  if v_uid in (r.passenger_id, r.driver_id) then
    update public.vtc_messages m set read_at = now() where m.ride_id = p_ride and m.driver_id = r.driver_id and m.from_driver = (v_uid = r.passenger_id) and m.read_at is null;
  elsif not (public.is_moderator() and exists (select 1 from public.sec_incidents i where i.service = 'vtc' and i.object_id = p_ride)) then return; end if;
  return query select m.id, m.from_driver, m.body, m.created_at, m.read_at from public.vtc_messages m where m.ride_id = p_ride and m.driver_id = r.driver_id order by m.id desc limit 200;
end $$;
create or replace function public.vtc_talks(p_rides uuid[]) returns table (ride_id uuid, as_driver boolean, other_name text, label text, at timestamptz, open boolean, unread int, messages int)
language sql stable security definer set search_path = public as $$
  select r.id, r.driver_id = auth.uid(), split_part(o.full_name, ' ', 1), r.pickup || ' → ' || r.dropoff, coalesce(r.scheduled_at, r.created_at), public.vtc_can_write(r), x.unread, x.n
  from public.vtc_rides r join public.profiles o on o.id = case when r.driver_id = auth.uid() then r.passenger_id else r.driver_id end
  cross join lateral (select count(*) filter (where m.read_at is null and m.from_driver <> (r.driver_id = auth.uid()))::int unread, count(*)::int n from public.vtc_messages m where m.ride_id = r.id and m.driver_id = r.driver_id) x
  where r.id = any (p_rides[1:30]) and auth.uid() in (r.passenger_id, r.driver_id) $$;

-- ========================= RÉCLAMATION COLIS : QUI EST RESPONSABLE =========================
alter table public.colis_claims add column fault text check (fault in ('compagnie', 'coursier', 'relais', 'transvia', 'expediteur', 'aucun')),
  add column fault_profile_id uuid references public.profiles(id), add column charged_fcfa int not null default 0 check (charged_fcfa >= 0);
create table public.colis_claim_replies (
  claim_id uuid not null references public.colis_claims(id),
  profile_id uuid not null references public.profiles(id),
  body text not null check (length(body) between 5 and 500),
  updated_at timestamptz not null default now(),
  primary key (claim_id, profile_id)
);
alter table public.colis_claim_replies enable row level security;
revoke all on public.colis_claim_replies from anon, authenticated;

-- Ceux qui ont eu le colis entre les mains, avec ce que chacun a reçu pour lui. Un coursier salarié engage sa compagnie.
create or replace function public.colis_parties(p_parcel uuid) returns table (profile_id uuid, party text, name text, got_fcfa int)
language sql stable security definer set search_path = public as $$
  with c as (select p.*, b.owner_id, b.name as company from public.colis_parcels p join public.bus_departures d on d.id = p.departure_id join public.bus_companies b on b.id = d.company_id where p.id = p_parcel),
       l as (select x.*, r.owner_id as relay_owner, r.name as relay_name from public.colis_legs x left join public.colis_relays r on r.id = x.relay_id where x.parcel_id = p_parcel),
       a as (
    select c.owner_id as who, 'compagnie' as party, c.company as name, c.company_net_fcfa + coalesce((select sum(l.courier_net_fcfa)::int from l where l.company_id is not null), 0) as got from c
     where exists (select 1 from public.colis_events e where e.parcel_id = c.id and e.status in ('depose', 'en_transit', 'arrive', 'livre')) or exists (select 1 from l where l.company_id is not null and l.status in ('recupere', 'terminee', 'echouee', 'retour'))
    union all
    select l.courier_id, 'coursier', p.full_name, l.courier_net_fcfa from l join public.profiles p on p.id = l.courier_id where l.company_id is null and l.status in ('recupere', 'terminee', 'echouee', 'retour')
    union all
    select l.relay_owner, 'relais', l.relay_name, l.relay_net_fcfa from l join c on true where l.relay_owner is not null and (l.relay_net_fcfa > 0 or c.place = case l.kind when 'collecte' then 'relais_depart' else 'relais_arrivee' end or (l.kind = 'collecte' and l.status in ('recupere', 'terminee'))))
  select a.who, a.party, min(a.name), sum(a.got)::int from a group by a.who, a.party $$;

create or replace function public.colis_claim_opened() returns trigger
language plpgsql security definer set search_path = public as $$
declare r record;
begin
  for r in select distinct x.profile_id from public.colis_parties(new.parcel_id) x where x.profile_id <> new.claimant_id loop
    perform public.notif_send(r.profile_id, 'reclamation-avis:' || new.id, 'Réclamation sur un colis : donnez votre version', (select ref from public.colis_parcels where id = new.parcel_id), '/colis/reclamations');
  end loop;
  return new;
exception when others then raise warning 'réclamation enregistrée, avis aux intervenants en échec : %', sqlerrm; return new;
end $$;
create trigger colis_claim_opened after insert on public.colis_claims for each row execute function public.colis_claim_opened();

-- Pour un intervenant : les réclamations où il a eu le colis. Jamais le nom du client.
create or replace function public.colis_claims_for_me() returns table (id uuid, ref text, route text, kind text, description text, status text, created_at timestamptz, party text, my_reply text, replied_at timestamptz, decision_note text, at_fault boolean, charged_fcfa int)
language sql stable security definer set search_path = public as $$
  select k.id, c.ref, d.origin || ' → ' || d.destination, k.kind::text, k.description, k.status::text, k.created_at, p.party, y.body, y.updated_at, case when k.fault_profile_id = auth.uid() then k.decision_note end,
         k.fault_profile_id is not distinct from auth.uid() and k.fault = p.party, case when k.fault_profile_id = auth.uid() then k.charged_fcfa else 0 end
  from public.colis_claims k join public.colis_parcels c on c.id = k.parcel_id join public.bus_departures d on d.id = c.departure_id
  cross join lateral public.colis_parties(k.parcel_id) p left join public.colis_claim_replies y on y.claim_id = k.id and y.profile_id = auth.uid()
  where auth.uid() is not null and p.profile_id = auth.uid() and k.claimant_id <> auth.uid() and (k.status = 'ouverte' or k.decided_at > now() - interval '60 days')
  order by k.status = 'ouverte' desc, k.created_at desc limit 50 $$;

create or replace function public.colis_claim_reply(p_claim uuid, p_body text) returns void
language plpgsql security definer set search_path = public as $$
declare k public.colis_claims; v_body text := trim(coalesce(p_body, '')); v_ref text;
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  select * into k from public.colis_claims where id = p_claim for share;
  if not found or k.claimant_id = auth.uid() or not exists (select 1 from public.colis_parties(k.parcel_id) p where p.profile_id = auth.uid()) then raise exception 'Réclamation introuvable'; end if;
  if k.status <> 'ouverte' then raise exception 'Cette réclamation est déjà décidée'; end if;
  if length(v_body) not between 5 and 500 then raise exception 'Réponse de 5 à 500 caractères'; end if;
  insert into public.colis_claim_replies (claim_id, profile_id, body) values (p_claim, auth.uid(), v_body) on conflict (claim_id, profile_id) do update set body = excluded.body, updated_at = now();
  select ref into v_ref from public.colis_parcels where id = k.parcel_id;
  perform public.notif_team('reclamation-reponse:' || p_claim, 'Réponse à une réclamation colis', v_ref);
  perform public.notif_send(k.claimant_id, 'reclamation-reponse:' || p_claim, 'Réponse à votre réclamation', v_ref, '/colis');
end $$;

-- Pour le client (sans nom de personne) et pour l'équipe (avec noms et sommes reçues) : la version de chacun, ou son silence.
create or replace function public.colis_claim_parties(p_claims uuid[]) returns table (claim_id uuid, party text, name text, profile_id uuid, got_fcfa int, body text, replied_at timestamptz)
language sql stable security definer set search_path = public as $$
  select k.id, p.party, case when s.team or p.party <> 'coursier' then p.name end, case when s.team then p.profile_id end, case when s.team then p.got_fcfa end, y.body, y.updated_at
  from public.colis_claims k cross join lateral public.colis_parties(k.parcel_id) p cross join lateral (select public.is_moderator() as team) s
  left join public.colis_claim_replies y on y.claim_id = k.id and y.profile_id = p.profile_id
  where k.id = any (p_claims[1:100]) and (k.claimant_id = auth.uid() or s.team) order by k.id, p.party $$;

-- Décision avec responsable. La reprise ne dépasse jamais l'indemnité, ni ce que la personne a reçu pour ce colis, ni son solde.
create or replace function public.colis_judge_claim(p_claim uuid, p_accept boolean, p_amount int, p_note text, p_fault text, p_profile uuid, p_charge boolean) returns void
language plpgsql security definer set search_path = public as $$
declare k public.colis_claims; v_ref text; v_charge int := 0; v_left int; v_got int; r record;
begin
  if not public.is_moderator() then raise exception 'Réservé à l''équipe Transvia'; end if;
  if p_fault is null or p_fault not in ('compagnie', 'coursier', 'relais', 'transvia', 'expediteur', 'aucun') then raise exception 'Indiquez qui est responsable'; end if;
  select * into k from public.colis_claims where id = p_claim for update;
  if not found or k.status <> 'ouverte' then raise exception 'Réclamation introuvable ou déjà traitée'; end if;
  if auth.uid() = k.claimant_id or exists (select 1 from public.colis_parties(k.parcel_id) x where x.profile_id = auth.uid()) then raise exception 'Vous êtes concerné par cette réclamation : un autre membre de l''équipe doit décider'; end if;
  if p_fault in ('compagnie', 'coursier', 'relais') then
    select x.got_fcfa into v_got from public.colis_parties(k.parcel_id) x where x.party = p_fault and x.profile_id = p_profile;
    if v_got is null then raise exception 'Cette personne n''a pas eu le colis'; end if;
  else p_profile := null; end if;
  perform public.colis_decide_claim(p_claim, p_accept, p_amount, p_note);
  select ref into v_ref from public.colis_parcels where id = k.parcel_id;
  if p_accept and coalesce(p_charge, false) and p_profile is not null then
    select greatest(least(p_amount, v_got, balance_fcfa), 0)::int into v_charge from public.wallets where profile_id = p_profile for update;
    if v_charge > 0 then
      perform public.wallet_post(p_profile, -v_charge, 'ajustement_equipe', 'Réclamation colis ' || v_ref, auth.uid());
      v_left := v_charge;                               -- la part reprise n'est plus comptée comme gagnée par le partenaire
      if p_fault = 'compagnie' then
        update public.colis_parcels set company_net_fcfa = company_net_fcfa - least(v_left, company_net_fcfa) where id = k.parcel_id;
        v_left := v_left - least(v_left, v_got - coalesce((select sum(courier_net_fcfa) from public.colis_legs where parcel_id = k.parcel_id and company_id is not null), 0))::int;
      end if;
      for r in select id, case when p_fault = 'relais' then relay_net_fcfa else courier_net_fcfa end as net from public.colis_legs l where l.parcel_id = k.parcel_id
                and case p_fault when 'relais' then exists (select 1 from public.colis_relays y where y.id = l.relay_id and y.owner_id = p_profile) when 'coursier' then l.courier_id = p_profile and l.company_id is null else l.company_id is not null end loop
        exit when v_left <= 0;
        if p_fault = 'relais' then update public.colis_legs set relay_net_fcfa = relay_net_fcfa - least(v_left, r.net) where id = r.id; else update public.colis_legs set courier_net_fcfa = courier_net_fcfa - least(v_left, r.net) where id = r.id; end if;
        v_left := v_left - least(v_left, r.net);
      end loop;
      if v_left <> 0 then raise exception 'Reprise impossible : montants incohérents'; end if;
    end if;
  end if;
  update public.colis_claims set fault = p_fault, fault_profile_id = p_profile, charged_fcfa = v_charge where id = p_claim;
  for r in select distinct x.profile_id from public.colis_parties(k.parcel_id) x where x.profile_id <> k.claimant_id loop
    perform public.notif_send(r.profile_id, 'reclamation-avis:' || p_claim, case when r.profile_id is distinct from p_profile then 'Réclamation colis close : vous n''êtes pas responsable' when v_charge > 0 then 'Réclamation colis : ' || public.notif_fcfa(v_charge) || ' repris sur votre Wallet' else 'Réclamation colis : vous êtes jugé responsable' end,
      v_ref || case when r.profile_id is not distinct from p_profile then '. ' || trim(p_note) else '' end, '/colis/reclamations');
  end loop;
  perform public.log_admin('colis réclamation : responsable ' || p_fault || case when v_charge > 0 then ', repris ' || v_charge else '' end, coalesce(p_profile, k.claimant_id), p_claim::text);
end $$;

-- ========================= TAUX DE RÉPONSE =========================
-- Part des conversations de 90 jours où le conducteur a répondu au premier message en moins de 24 h. Rien avant 3 conversations.
create or replace function public.carpool_reply_facts(p_driver uuid) returns table (asked int, rate int, hours numeric)
language sql stable security definer set search_path = public as $$
  with f as (select m.trip_id, m.passenger_id, min(m.created_at) as at from public.carpool_messages m join public.carpool_trips t on t.id = m.trip_id
              where t.driver_id = p_driver and not m.from_driver and m.created_at > now() - interval '90 days' group by 1, 2),
       a as (select f.at, (select min(y.created_at) from public.carpool_messages y where y.trip_id = f.trip_id and y.passenger_id = f.passenger_id and y.from_driver and y.created_at > f.at) as back from f),
       n as (select * from a where back is not null or at < now() - interval '24 hours')     -- un message récent sans réponse ne compte pas encore
  select count(*)::int, case when count(*) >= 3 then round(100.0 * count(*) filter (where back <= at + interval '24 hours') / count(*))::int end,
         case when count(*) >= 3 then round((percentile_cont(0.5) within group (order by extract(epoch from back - at)) filter (where back is not null) / 3600)::numeric, 1) end from n $$;
create or replace function public.carpool_reply_rates(p_trips uuid[]) returns table (trip_id uuid, asked int, rate int, hours numeric)
language sql stable security definer set search_path = public as $$
  select t.id, f.asked, f.rate, f.hours from public.carpool_trips t cross join lateral public.carpool_reply_facts(t.driver_id) f where t.id = any (p_trips[1:50]) and auth.uid() is not null and public.carpool_can_see(t.id) $$;
create or replace function public.carpool_reply_mine() returns table (asked int, rate int, hours numeric)
language sql stable security definer set search_path = public as $$ select f.* from public.carpool_reply_facts(auth.uid()) f where auth.uid() is not null $$;

-- ========================= DROITS =========================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname as name from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('vtc_can_write', 'vtc_send', 'vtc_thread', 'vtc_talks', 'colis_parties', 'colis_claim_opened', 'colis_claims_for_me', 'colis_claim_reply', 'colis_claim_parties', 'colis_judge_claim', 'carpool_reply_facts', 'carpool_reply_rates', 'carpool_reply_mine') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.name not in ('vtc_can_write', 'colis_parties', 'colis_claim_opened', 'carpool_reply_facts') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
