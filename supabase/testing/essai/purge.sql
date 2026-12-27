-- Efface tout le jeu d'essai : comptes « @essai.transvia.invalid », tout ce qui s'y rattache, et ce que le Fondateur a créé depuis.
do $purge$
declare b uuid; f record; n int; m int; tb text;
begin
  select p.id into b from public.profiles p join auth.users u on u.id = p.id where p.staff_role = 'fondateur' and u.email not like '%@essai.transvia.invalid' order by p.created_at limit 1;
  if b is null then raise exception 'Fondateur introuvable'; end if;
  create temp table doomed (t oid, c tid, primary key (t, c)) on commit drop;
  insert into doomed select 'public.profiles'::regclass, p.ctid from public.profiles p join auth.users u on u.id = p.id where u.email like '%@essai.transvia.invalid';
  -- lignes créées par le Fondateur lui-même
  for f in select conrelid::regclass::text tbl, a.attname col from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] where contype = 'f' and confrelid = 'public.profiles'::regclass and conrelid::regclass::text not in ('wallets', 'public.wallets', 'profiles', 'countries', 'service_closures') loop
    execute format('insert into doomed select %L::regclass, ctid from %s where %I = $1 on conflict do nothing', f.tbl, f.tbl, f.col) using b;
  end loop;
  loop
    m := 0;
    for f in select conrelid::regclass::text tbl, a.attname col, confrelid::regclass::text ptbl, pa.attname pcol from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1] join pg_attribute pa on pa.attrelid = c.confrelid and pa.attnum = c.confkey[1] join pg_class pc on pc.oid = c.confrelid where contype = 'f' and pc.relnamespace = 'public'::regnamespace loop
      execute format('insert into doomed select %L::regclass, x.ctid from %s x where exists (select 1 from %s p join doomed d on d.t = %L::regclass and d.c = p.ctid where p.%I = x.%I) on conflict do nothing', f.tbl, f.tbl, f.ptbl, f.ptbl, f.pcol, f.col);
      get diagnostics n = row_count; m := m + n;
    end loop;
    exit when m = 0;
  end loop;
  -- les déclencheurs du site (journal inaltérable, notifications…) sont coupés le temps de l'effacement, puis remis
  create temp table doomed_tables on commit drop as select distinct t from doomed;
  for tb in select t::regclass::text from doomed_tables loop execute format('alter table %s disable trigger user', tb); end loop;
  for i in 1 .. 30 loop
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
  for tb in select distinct t::regclass::text from doomed_tables loop execute format('alter table %s enable trigger user', tb); end loop;
end $purge$;
