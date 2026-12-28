-- Efface tout le jeu d'essai : comptes « @essai.transvia.invalid », tout ce qui s'y rattache, et ce que le Fondateur a créé pour ses essais.
-- 1. Lancer tel quel : RÉPÉTITION, rien n'est effacé ; le bilan s'affiche dans le message d'erreur.
-- 2. Remplacer « repetition boolean := true » par false pour effacer vraiment. Tout se fait en une fois : en cas de problème, rien ne change.
do $purge$
declare
  repetition boolean := true;
  -- Réglages personnels du Fondateur, gardés : appareils et alertes, code PIN, connexions, contacts de confiance, code de parrainage.
  gardes text[] := array['wallets', 'profiles', 'countries', 'service_closures', 'push_devices', 'push_prefs', 'sec_pins', 'sec_pin_unlocks', 'sec_logins', 'sec_contacts', 'adv_refcodes'];
  b uuid; f record; n int; m int; tb text; v_bilan text; v_total int; v_reels text; v_reste int;
begin
  if (select count(*) from public.profiles p join auth.users u on u.id = p.id where p.staff_role = 'fondateur' and u.email not like '%@essai.transvia.invalid') <> 1 then raise exception 'Il faut exactement un Fondateur réel'; end if;
  select p.id into b from public.profiles p join auth.users u on u.id = p.id where p.staff_role = 'fondateur' and u.email not like '%@essai.transvia.invalid';
  create temp table doomed (t oid, c tid, primary key (t, c)) on commit drop;
  insert into doomed select 'public.profiles'::regclass, p.ctid from public.profiles p join auth.users u on u.id = p.id where u.email like '%@essai.transvia.invalid';
  -- Lignes créées par le Fondateur lui-même
  for f in select r.relname tbl, a.attname col from pg_constraint c join pg_class r on r.oid = c.conrelid join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] where c.contype = 'f' and c.confrelid = 'public.profiles'::regclass and r.relname <> all(gardes) loop
    execute format('insert into doomed select %L::regclass, ctid from public.%I where %I = $1 %s on conflict do nothing', 'public.' || f.tbl, f.tbl, f.col, case when f.tbl = 'admin_log' then 'and action not ilike ''%sauvegarde%''' else '' end) using b;
  end loop;
  -- Puis tout ce qui dépend de ces lignes
  loop
    m := 0;
    for f in select r.relname tbl, a.attname col, pc.relname ptbl, pa.attname pcol from pg_constraint c join pg_class r on r.oid = c.conrelid join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] join pg_attribute pa on pa.attrelid = c.confrelid and pa.attnum = c.confkey[1] join pg_class pc on pc.oid = c.confrelid where c.contype = 'f' and pc.relnamespace = 'public'::regnamespace and r.relnamespace = 'public'::regnamespace loop
      execute format('insert into doomed select %L::regclass, x.ctid from public.%I x where exists (select 1 from public.%I p join doomed d on d.t = %L::regclass and d.c = p.ctid where p.%I = x.%I) on conflict do nothing', 'public.' || f.tbl, f.tbl, f.ptbl, 'public.' || f.ptbl, f.pcol, f.col);
      get diagnostics n = row_count; m := m + n;
    end loop;
    exit when m = 0;
  end loop;
  -- Une vraie personne, autre que le Fondateur, ne doit rien perdre.
  create temp table touches (nom text) on commit drop;
  for f in select r.relname tbl, a.attname col from pg_constraint c join pg_class r on r.oid = c.conrelid join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] where c.contype = 'f' and c.confrelid = 'public.profiles'::regclass and r.relnamespace = 'public'::regnamespace loop
    execute format('insert into touches select %L from public.%I x join doomed d on d.t = %L::regclass and d.c = x.ctid join auth.users u on u.id = x.%I where u.id <> $1 and u.email not like ''%%@essai.transvia.invalid''', f.tbl, f.tbl, 'public.' || f.tbl, f.col) using b;
  end loop;
  select string_agg(nom || ' ' || k, ', ' order by nom) into v_reels from (select nom, count(*) k from touches group by nom) x;
  select string_agg(t::regclass::text || ' ' || k, ', ' order by k desc, t::regclass::text), sum(k) into v_bilan, v_total from (select t, count(*) k from doomed group by t) x;
  if v_reels is not null then raise exception 'ARRÊT, rien n''est effacé : de vraies personnes ont utilisé des données d''essai (%). À régler avant.', v_reels; end if;
  -- Les déclencheurs du site (journal inaltérable, notifications…) sont coupés le temps de l'effacement, puis remis.
  create temp table doomed_tables on commit drop as select distinct t from doomed;
  for tb in select t::regclass::text from doomed_tables loop execute format('alter table %s disable trigger user', tb); end loop;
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
  update public.wallets w set balance_fcfa = coalesce((select sum(amount_fcfa) from public.wallet_entries e where e.profile_id = w.profile_id), 0) where profile_id = b;
  update public.profiles set id_verified = false where id = b;
  for tb in select t::regclass::text from doomed_tables loop execute format('alter table %s enable trigger user', tb); end loop;
  select count(*) into v_reste from public.profiles where full_name like '%(essai)%';
  if v_reste > 0 then raise exception 'Il reste % compte(s) « (essai) »', v_reste; end if;
  if repetition then raise exception 'RÉPÉTITION RÉUSSIE, rien n''est effacé. À effacer : % lignes (%). Comptes gardés : %.', v_total, v_bilan, (select count(*) from public.profiles); end if;
end $purge$;
