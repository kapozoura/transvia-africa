// Transforme un fichier .tvs en script SQL à passer sur une base Transvia NEUVE (toutes les migrations appliquées, aucun compte).
// Usage : TVS_MOT_DE_PASSE='…' node --experimental-strip-types supabase/restauration/restaurer.mjs sauvegarde.tvs restauration.sql
// Ne jamais ranger ici le fichier .tvs ni le script produit : le dépôt est public.
import { readFileSync, writeFileSync } from "node:fs";
import { unseal, rowsOf } from "../../lib/sauvegarde.ts";

const [, , input, output] = process.argv, password = process.env.TVS_MOT_DE_PASSE;
if (!input || !output || !password) { console.error("Il faut : le fichier .tvs, le script à créer, et le mot de passe dans TVS_MOT_DE_PASSE."); process.exit(1); }
const file = readFileSync(input);
const b = await unseal(file.buffer.slice(file.byteOffset, file.byteOffset + file.length), password);
// Texte SQL entre balises : la balise n'apparaît jamais dans les données.
const quote = (value) => { const text = JSON.stringify(value); let tag = "$tv$"; for (let i = 0; text.includes(tag); i++) tag = `$tv${i}$`; return tag + text + tag; };
const parts = (rows, size = 500) => Array.from({ length: Math.ceil(rows.length / size) }, (_, i) => rows.slice(i * size, i * size + size));
const names = Object.keys(b.tables);
if (names.some((t) => !/^[a-z_0-9]+$/.test(t))) throw new Error("Nom de table inattendu");

const sql = [`-- Sauvegarde du ${b.made_at} : ${b.accounts.length} comptes, ${rowsOf(b)} lignes. Contient des données privées.
begin;
set local statement_timeout = 0;
do $$ begin if exists (select 1 from auth.users) then raise exception 'Cette base contient déjà des comptes : la restauration se fait seulement sur une base neuve'; end if; end $$;
create temp table tv_tables (name text primary key) on commit drop;
insert into tv_tables select jsonb_array_elements_text(${quote(names)}::jsonb);
do $$ declare m text; begin select string_agg(name, ', ') into m from tv_tables where to_regclass('public.' || name) is null; if m is not null then raise exception 'Tables absentes de cette base (migrations manquantes ?) : %', m; end if; end $$;`];
for (const rows of parts(b.accounts)) sql.push(`do $do$
declare a jsonb := ${quote(rows)};
begin
  if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users' and column_name = 'instance_id') then
    insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at, confirmation_token, recovery_token, email_change_token_new, email_change)
      select '00000000-0000-0000-0000-000000000000', (x->>'id')::uuid, 'authenticated', 'authenticated', x->>'email', '', now(), '{"provider": "email", "providers": ["email"]}', coalesce(x->'meta', '{}'), (x->>'created_at')::timestamptz, now(), '', '', '', '' from jsonb_array_elements(a) x;
    insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
      select x->>'id', (x->>'id')::uuid, jsonb_build_object('sub', x->>'id', 'email', x->>'email', 'email_verified', true), 'email', (x->>'created_at')::timestamptz, now() from jsonb_array_elements(a) x;
  else
    insert into auth.users (id, email, raw_user_meta_data, created_at) select (x->>'id')::uuid, x->>'email', coalesce(x->'meta', '{}'), (x->>'created_at')::timestamptz from jsonb_array_elements(a) x;
  end if;
end $do$;`);
sql.push(`-- Les déclencheurs ne rejouent rien (ni notification, ni mouvement) et les liens entre tables sont contrôlés à la fin.
do $$ declare r record; begin
  for r in select c.oid::regclass as t from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' loop execute format('alter table %s disable trigger user', r.t); end loop;
  for r in select conrelid::regclass as t, conname from pg_constraint where contype = 'f' and connamespace = 'public'::regnamespace loop execute format('alter table %s alter constraint %I deferrable initially deferred', r.t, r.conname); end loop;
  execute (select 'truncate ' || string_agg(c.oid::regclass::text, ', ') from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r');
end $$;`);
for (const t of names) for (const rows of parts(b.tables[t])) sql.push(`insert into public.${t} overriding system value select * from jsonb_populate_recordset(null::public.${t}, ${quote(rows)}::jsonb);`);
sql.push(`set constraints all immediate;
do $$ declare r record; n bigint; begin
  for r in select conrelid::regclass as t, conname from pg_constraint where contype = 'f' and connamespace = 'public'::regnamespace loop execute format('alter table %s alter constraint %I not deferrable', r.t, r.conname); end loop;
  for r in select c.oid::regclass as t from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' loop execute format('alter table %s enable trigger user', r.t); end loop;
  -- Compteurs automatiques : on repart après le plus grand numéro.
  for r in select a.attrelid::regclass as t, a.attname as c, pg_get_serial_sequence(a.attrelid::regclass::text, a.attname) as s from pg_attribute a join pg_class k on k.oid = a.attrelid where k.relnamespace = 'public'::regnamespace and k.relkind = 'r' and a.attnum > 0 and not a.attisdropped and pg_get_serial_sequence(a.attrelid::regclass::text, a.attname) is not null loop
    execute format('select coalesce(max(%I), 0) from %s', r.c, r.t) into n; perform setval(r.s, greatest(n, 1), n > 0);
  end loop;
end $$;
do $$ declare e jsonb := ${quote(Object.fromEntries(names.map((t) => [t, b.tables[t].length])))}; k text; n bigint; begin
  for k in select jsonb_object_keys(e) loop execute format('select count(*) from public.%I', k) into n; if n <> (e->>k)::bigint then raise exception 'Table % : % lignes au lieu de %', k, n, e->>k; end if; end loop;
end $$;
commit;`);
writeFileSync(output, sql.join("\n") + "\n", { mode: 0o600 });
console.log(`${output} : ${b.accounts.length} comptes, ${rowsOf(b)} lignes, ${b.files.length} fichier(s) non inclus. Sauvegarde du ${b.made_at}.`);
