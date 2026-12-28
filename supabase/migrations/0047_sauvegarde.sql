-- Lot 42 — Sauvegarde de secours téléchargée par le Fondateur, en attendant des sauvegardes automatiques.
-- Une seule lecture, donc un état cohérent de toutes les tables. Le fichier est chiffré dans le navigateur avant d'être enregistré.
-- N'y sont pas : mots de passe, clés d'envoi des alertes, connexions en cours, positions en direct, contenu des photos et documents.

-- Tables qui n'ont de sens que sur l'instant ou qui portent un secret du site.
create or replace function public.backup_skip() returns text[] language sql immutable set search_path = public as $$ select array['push_keys', 'push_tickets', 'push_jobs', 'push_devices', 'sec_pin_unlocks', 'vtc_live', 'bus_holds'] $$;
create or replace function public.backup_size() returns bigint
language sql stable security definer set search_path = public as $$ select coalesce(sum(pg_relation_size(c.oid) + coalesce(pg_relation_size(nullif(c.reltoastrelid, 0)), 0)), 0)::bigint from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname <> all(public.backup_skip()) $$;

create or replace function public.backup_state() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and staff_role = 'fondateur') then raise exception 'Réservé au Fondateur'; end if;
  return jsonb_build_object('last_at', (select max(created_at) from public.admin_log where action = 'sauvegarde'), 'fresh', public.sec_fresh(), 'bytes', public.backup_size(), 'files', (select count(*) from storage.objects));
end;
$$;

create or replace function public.backup_all() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb := '{}'; x jsonb; r record; v_name text;
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and staff_role = 'fondateur') then raise exception 'Réservé au Fondateur'; end if;
  -- Un téléphone laissé ouvert ne suffit pas pour emporter toutes les données.
  if not public.sec_fresh() then raise exception 'Par sécurité, déconnectez-vous, reconnectez-vous avec votre mot de passe, puis revenez ici dans les 10 minutes'; end if;
  if public.backup_size() > 40 * 1024 * 1024 then raise exception 'La base est devenue trop grosse pour ce bouton : il faut les sauvegardes automatiques de Supabase'; end if;
  if exists (select 1 from public.admin_log where action = 'sauvegarde' and created_at > now() - interval '1 minute') then raise exception 'Une sauvegarde vient d''être faite : attendez une minute'; end if;
  insert into public.admin_log (actor_id, action, detail) values (auth.uid(), 'sauvegarde', 'Copie complète des données téléchargée');
  select full_name into v_name from public.profiles where id = auth.uid();
  for r in select id from public.profiles where staff_role = 'fondateur' loop
    perform public.notif_send(r.id, 'sauvegarde', 'Sauvegarde complète téléchargée', 'Par ' || coalesce(nullif(v_name, ''), 'un fondateur') || '. Si ce n''est pas vous, changez votre mot de passe', '/admin/sauvegarde', true);
  end loop;
  for r in select c.relname from pg_class c where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname <> all(public.backup_skip()) order by c.relname loop
    execute format('select coalesce(jsonb_agg(to_jsonb(t)), ''[]'') from public.%I t', r.relname) into x;
    v := v || jsonb_build_object(r.relname, x);
  end loop;
  return jsonb_build_object('format', 'transvia-1', 'made_at', now(), 'skipped', to_jsonb(public.backup_skip()), 'tables', v,
    'accounts', (select coalesce(jsonb_agg(jsonb_build_object('id', u.id, 'email', u.email, 'created_at', u.created_at, 'meta', u.raw_user_meta_data)), '[]') from auth.users u),
    'files', (select coalesce(jsonb_agg(jsonb_build_object('bucket', o.bucket_id, 'name', o.name)), '[]') from storage.objects o));
end;
$$;

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'backup\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('backup_state', 'backup_all') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
