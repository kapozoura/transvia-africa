-- Tests réels du Lot 36, suite (droits par défaut).
create table public.essai_droits (id int);
do $$
begin
  if exists (select 1 from information_schema.role_table_grants where table_schema = 'public' and grantee in ('anon', 'authenticated') and privilege_type <> 'SELECT') then raise exception 'ECHEC : droit inutile restant'; end if;
  raise notice 'OK   lecture seule sur toutes les tables';
  if exists (select 1 from information_schema.role_table_grants where table_name = 'essai_droits' and grantee in ('anon', 'authenticated')) then raise exception 'ECHEC : nouvelle table ouverte'; end if;
  raise notice 'OK   une nouvelle table est fermée';
  if exists (select 1 from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'S' and (has_sequence_privilege('anon', c.oid, 'usage') or has_sequence_privilege('authenticated', c.oid, 'usage'))) then raise exception 'ECHEC : compteur ouvert'; end if;
  raise notice 'OK   compteurs fermés';
  if not has_column_privilege('authenticated', 'public.profiles', 'phone', 'update') or not has_table_privilege('authenticated', 'public.wallets', 'select') then raise exception 'ECHEC : droit utile perdu'; end if;
  raise notice 'OK   les droits utiles restent';
end $$;
drop table public.essai_droits;
