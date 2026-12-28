-- Lot 36, suite : Supabase donne par défaut des droits que le site n'utilise jamais (vider une table, y poser un déclencheur, s'y rattacher).
-- Le site n'a aucun moyen de les employer ; on les retire quand même, et les prochaines tables ne les auront plus.
do $$
declare t record;
begin
  for t in select c.oid::regclass as tbl from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v', 'p') loop
    execute format('revoke truncate, trigger, references on %s from anon, authenticated', t.tbl);
  end loop;
end $$;
alter default privileges in schema public revoke all on tables from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
do $$
declare s record;
begin
  for s in select c.oid::regclass as seq from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'S' loop
    execute format('revoke all on sequence %s from anon, authenticated', s.seq);
  end loop;
end $$;
