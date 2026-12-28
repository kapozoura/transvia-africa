-- Efface tout ce qui est fictif avant l'ouverture au public.
--  · Comptes « @essai.transvia.invalid » et tout ce qui s'y rattache.
--  · Tout ce que le Fondateur a créé pour ses essais (il garde son compte, ses réglages et ses points « Prêt à ouvrir »).
--  · Pour tout le monde : les opérations et l'argent (billets, courses, colis, paiements, Wallets…). Avant l'ouverture, l'argent est fictif, donc ces opérations aussi.
--  · Les vraies personnes gardent : compte, identité, rôles, documents, véhicules, compagnies, départs, trajets, annonces, lignes, boutiques, équipes, messages à l'équipe.
-- 1. Lancer tel quel : RÉPÉTITION, rien n'est effacé ; le bilan s'affiche dans le message d'erreur.
-- 2. Remplacer « repetition boolean := true » par false pour effacer vraiment. Tout se fait en une fois : en cas de problème, rien ne change.
do $purge$
declare
  repetition boolean := true;
  -- Réglages du site et réglages personnels du Fondateur : jamais effacés à cause de lui.
  gardes text[] := array['wallets', 'profiles', 'countries', 'service_closures', 'pay_config', 'launch_marks', 'push_devices', 'push_prefs', 'sec_pins', 'sec_pin_unlocks', 'sec_logins', 'sec_contacts', 'adv_refcodes'];
  -- Le Fondateur a seulement décidé, écrit ou scanné : la ligne concerne quelqu'un d'autre, c'est ce quelqu'un qui compte.
  decisions text[] := array['decided_by', 'actor_id', 'target_profile_id', 'created_by', 'author_id', 'closed_by', 'changed_by', 'done_by', 'by_id', 'desk_by', 'tagged_by', 'returned_by', 'checked_by', 'dispute_by', 'fault_profile_id'];
  operations text[] := array['bus_bookings', 'bus_holds', 'bus_queue_tickets', 'carpool_bookings', 'carpool_messages', 'vtc_rides', 'vtc_series', 'colis_parcels', 'fret_missions', 'rental_bookings', 'tp_passes', 'corp_orders', 'corp_requests', 'corp_credit_moves', 'corp_invoices',
    'wallet_entries', 'pay_orders', 'pay_tickets', 'fin_moves', 'adv_moves', 'adv_uses', 'sec_incidents', 'sec_ratings', 'sec_shares', 'live_spots'];
  -- Ce qu'une vraie personne ne doit jamais perdre : si une de ces lignes est touchée, on s'arrête.
  proteges text[] := array['identity_checks.profile_id', 'profile_roles.profile_id', 'documents.owner_id', 'support_tickets.profile_id', 'bus_companies.owner_id', 'carpool_vehicles.owner_id', 'carpool_trips.driver_id', 'carpool_circles.owner_id', 'carpool_women.profile_id', 'colis_couriers.profile_id', 'colis_relays.owner_id',
    'fret_companies.owner_id', 'fret_fleets.owner_id', 'fret_trucks.owner_id', 'rental_vehicles.owner_id', 'tp_operators.profile_id', 'vtc_fleets.owner_id', 'vtc_vehicles.owner_id', 'vtc_drivers.profile_id', 'partner_starts.profile_id', 'trip_wishes.profile_id', 'favorites.profile_id', 'sec_contacts.profile_id'];
  b uuid; f record; n int; m int; tb text; v_bilan text; v_total int; v_reels text; v_liens text; v_ops text; v_reste int; v_ecart bigint;
begin
  -- ---------- Vérifications avant de toucher à quoi que ce soit ----------
  if (select mode from public.pay_config) = 'reel' or exists (select 1 from public.pay_orders where live) or exists (select 1 from public.wallet_entries where kind::text in ('recharge', 'retrait')) then raise exception 'REFUSÉ : le site a de vrais paiements. Ce fichier ne doit plus jamais servir.'; end if;
  if (select count(*) from public.profiles p join auth.users u on u.id = p.id where p.staff_role = 'fondateur' and u.email not like '%@essai.transvia.invalid') <> 1 then raise exception 'Il faut exactement un Fondateur réel'; end if;
  for tb in select unnest(gardes || operations) union select split_part(unnest(proteges), '.', 1) loop if to_regclass('public.' || tb) is null then raise exception 'Table inconnue : % (la base a changé, relire ce fichier)', tb; end if; end loop;
  -- Une table ajoutée plus tard et reliée à une personne doit être étudiée avant l'effacement.
  select string_agg(distinct r.relname, ', ') into v_reels from pg_constraint c join pg_class r on r.oid = c.conrelid where c.contype = 'f' and c.confrelid = 'public.profiles'::regclass and r.relnamespace = 'public'::regnamespace and r.relname <> all(gardes || operations) and r.relname not in (select split_part(x, '.', 1) from unnest(proteges) x)
    and r.relname <> all(array['admin_log', 'adv_codes', 'adv_referrals', 'bus_bags', 'bus_departures', 'bus_drivers', 'bus_ratings', 'bus_staff', 'carpool_members', 'colis_claim_replies', 'colis_claims', 'colis_events', 'colis_legs', 'colis_photos', 'colis_signatures', 'colis_staff', 'corp_credits', 'fret_claims', 'fret_company_members', 'fret_drivers', 'fret_drops', 'fret_events', 'fret_offers', 'fret_photos', 'fret_ratings',
      'growth_campaigns', 'growth_sends', 'growth_signups', 'idea_votes', 'ideas', 'notifications', 'rental_photos', 'sec_sos', 'support_messages', 'team_messages', 'tp_checks', 'tp_controllers', 'tp_favorites', 'vtc_assignments', 'vtc_drops', 'vtc_live', 'vtc_lost_items', 'vtc_messages']);
  if v_reels is not null then raise exception 'Tables ajoutées depuis la dernière répétition : %. Relire ce fichier avant d''effacer.', v_reels; end if;
  select p.id into b from public.profiles p join auth.users u on u.id = p.id where p.staff_role = 'fondateur' and u.email not like '%@essai.transvia.invalid';
  create temp table reels on commit drop as select p.id from public.profiles p join auth.users u on u.id = p.id where p.id <> b and u.email not like '%@essai.transvia.invalid';

  -- ---------- Ce qui part ----------
  create temp table doomed (t oid, c tid, primary key (t, c)) on commit drop;
  insert into doomed select 'public.profiles'::regclass, p.ctid from public.profiles p join auth.users u on u.id = p.id where u.email like '%@essai.transvia.invalid';
  foreach tb in array operations loop execute format('insert into doomed select %L::regclass, ctid from public.%I on conflict do nothing', 'public.' || tb, tb); end loop;
  for f in select r.relname tbl, a.attname col from pg_constraint c join pg_class r on r.oid = c.conrelid join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] where c.contype = 'f' and c.confrelid = 'public.profiles'::regclass and r.relnamespace = 'public'::regnamespace and r.relname <> all(gardes) and a.attname <> all(decisions) loop
    execute format('insert into doomed select %L::regclass, ctid from public.%I where %I = $1 on conflict do nothing', 'public.' || f.tbl, f.tbl, f.col) using b;
  end loop;
  -- Écrits du Fondateur qui ne concernent personne d'autre. Son journal garde les sauvegardes et la préparation de l'ouverture.
  insert into doomed select 'public.adv_codes'::regclass, ctid from public.adv_codes where author_id = b on conflict do nothing;
  insert into doomed select 'public.growth_campaigns'::regclass, ctid from public.growth_campaigns where author_id = b on conflict do nothing;
  insert into doomed select 'public.team_messages'::regclass, ctid from public.team_messages where author_id = b on conflict do nothing;
  insert into doomed select 'public.admin_log'::regclass, ctid from public.admin_log where actor_id = b and (target_profile_id is null or target_profile_id = b) and action not ilike '%sauvegarde%' and action <> 'ouverture' on conflict do nothing;
  -- Avertissements des vraies personnes sur des opérations effacées : ils mèneraient à des pages vides.
  insert into doomed select 'public.notifications'::regclass, x.ctid from public.notifications x join reels r on r.id = x.profile_id where split_part(x.topic, ':', 1) not in ('role', 'identite', 'document', 'message', 'aide', 'idee', 'femmes', 'relais', 'ligne', 'membre', 'equipe', 'fonction', 'connexion', 'pin', 'service', 'aide-partenaire') on conflict do nothing;
  -- Puis tout ce qui dépend de ces lignes.
  loop
    m := 0;
    for f in select r.relname tbl, a.attname col, pc.relname ptbl, pa.attname pcol from pg_constraint c join pg_class r on r.oid = c.conrelid join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] join pg_attribute pa on pa.attrelid = c.confrelid and pa.attnum = c.confkey[1] join pg_class pc on pc.oid = c.confrelid where c.contype = 'f' and pc.relnamespace = 'public'::regnamespace and r.relnamespace = 'public'::regnamespace loop
      execute format('insert into doomed select %L::regclass, x.ctid from public.%I x where exists (select 1 from public.%I p join doomed d on d.t = %L::regclass and d.c = p.ctid where p.%I = x.%I) on conflict do nothing', 'public.' || f.tbl, f.tbl, f.ptbl, 'public.' || f.ptbl, f.pcol, f.col);
      get diagnostics n = row_count; m := m + n;
    end loop;
    exit when m = 0;
  end loop;

  -- ---------- Vraies personnes ----------
  create temp table touches (nom text, protege boolean) on commit drop;
  for f in select r.relname tbl, a.attname col from pg_constraint c join pg_class r on r.oid = c.conrelid join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] where c.contype = 'f' and c.confrelid = 'public.profiles'::regclass and r.relnamespace = 'public'::regnamespace and a.attname <> all(decisions) loop
    execute format('insert into touches select %L, %L from public.%I x join doomed d on d.t = %L::regclass and d.c = x.ctid join reels r on r.id = x.%I', f.tbl, (f.tbl || '.' || f.col) = any(proteges), f.tbl, 'public.' || f.tbl, f.col);
  end loop;
  select string_agg(nom || ' ' || k, ', ' order by nom) filter (where protege), string_agg(nom || ' ' || k, ', ' order by nom) filter (where not protege) into v_reels, v_ops from (select nom, protege, count(*) k from touches group by 1, 2) x;
  if v_reels is not null then raise exception 'ARRÊT, rien n''est effacé : de vraies personnes perdraient des informations à garder (%). Exemple : un vrai chauffeur qui conduit un véhicule d''essai. À régler avant.', v_reels; end if;
  select string_agg(t::regclass::text || ' ' || k, ', ' order by k desc, t::regclass::text), sum(k) into v_bilan, v_total from (select t, count(*) k from doomed group by t) x;

  -- ---------- Effacement ----------
  -- Les déclencheurs du site (journal inaltérable, notifications…) sont coupés le temps de l'effacement, puis remis.
  create temp table coupees on commit drop as select t from doomed union select unnest(array['public.wallets', 'public.profiles', 'public.adv_referrals']::regclass[])::oid;
  for tb in select t::regclass::text from coupees loop execute format('alter table %s disable trigger user', tb); end loop;
  for i in 1 .. 40 loop
    for tb in select distinct t::regclass::text from doomed loop
      begin
        execute format('delete from %s x using doomed d where d.t = %L::regclass and d.c = x.ctid', tb, tb);
        delete from doomed where t = tb::regclass;
      exception when foreign_key_violation then null; end;
    end loop;
    exit when not exists (select 1 from doomed);
  end loop;
  if exists (select 1 from doomed) then raise exception 'Effacement incomplet : %', (select string_agg(distinct t::regclass::text, ', ') from doomed); end if;
  delete from auth.users where email like '%@essai.transvia.invalid';
  update public.wallets set balance_fcfa = 0 where balance_fcfa <> 0;
  update public.adv_referrals set paid_at = null where paid_at is not null;
  update public.profiles set id_verified = false where id = b;
  for tb in select t::regclass::text from coupees loop execute format('alter table %s enable trigger user', tb); end loop;

  -- ---------- Contrôles après ----------
  select count(*) into v_reste from public.profiles where full_name like '%(essai)%';
  if v_reste > 0 then raise exception 'Il reste % compte(s) « (essai) »', v_reste; end if;
  if (select count(*) from public.profiles) <> (select count(*) from reels) + 1 or (select count(*) from auth.users) <> (select count(*) from reels) + 1 then raise exception 'Le nombre de comptes gardés n''est pas le bon'; end if;
  if exists (select 1 from public.wallet_entries) or exists (select 1 from public.pay_orders) or exists (select 1 from public.wallets where balance_fcfa <> 0) then raise exception 'Il reste de l''argent fictif'; end if;
  if (select count(*) from public.pay_config) <> 1 or (select count(*) from public.adv_settings) <> 1 or not exists (select 1 from public.countries) or not exists (select 1 from public.role_catalog) then raise exception 'Un réglage du site a disparu'; end if;
  perform set_config('request.jwt.claim.sub', b::text, true); perform set_config('request.jwt.claims', jsonb_build_object('sub', b, 'role', 'authenticated')::text, true);
  select abs(gap_fcfa) + abs(entries_gap_fcfa) + abs(wallets_fcfa) + abs(held_fcfa) + abs(margin_fcfa) into v_ecart from public.fin_overview();
  if v_ecart <> 0 then raise exception 'La comptabilité n''est pas à zéro : %', v_ecart; end if;
  if exists (select 1 from pg_trigger where tgrelid::regclass::text not like 'pg_%' and tgenabled = 'D' and not tgisinternal) then raise exception 'Un déclencheur est resté coupé'; end if;
  if repetition then raise exception 'RÉPÉTITION RÉUSSIE, rien n''est effacé. À effacer : % lignes (%). Comptes gardés : %, dont % autre(s) que le Fondateur. Essais de ces vraies personnes effacés aussi : %.', v_total, v_bilan, (select count(*) from public.profiles), (select count(*) from reels), coalesce(v_ops, 'aucun'); end if;
end $purge$;
