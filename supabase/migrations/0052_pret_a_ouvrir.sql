-- Lot 50 — « Prêt à ouvrir » : ce qui bloque encore l'ouverture au public. Mesuré par la base quand c'est possible, coché par le Fondateur sinon.

-- Résultat du dernier passage des tâches automatiques : jusqu'ici une tâche en panne ne se voyait nulle part.
create table public.sys_runs (one boolean primary key default true check (one), at timestamptz not null default now(), result jsonb not null);
create table public.launch_marks (
  key text primary key check (key in ('emails', 'sauvegarde_auto', 'cadre', 'textes', 'assurance', 'telephones', 'hebergement', 'domaine', 'traductions', 'carte', 'mots_de_passe', 'restauration', 'tarifs')),
  done_by uuid not null references public.profiles(id),
  done_at timestamptz not null default now(),
  note text not null default '' check (length(note) <= 200)
);

create or replace function public.sys_tick() returns jsonb
language plpgsql security definer set search_path = public as $$
declare f text; n int; v jsonb := '{}';
begin
  perform set_config('transvia.tick', 'on', true);
  foreach f in array array['bus_remind', 'vtc_sweep', 'carpool_release', 'fret_sweep', 'rental_sweep', 'tp_sweep', 'vtc_series_run', 'maint_remind', 'colis_unkeep', 'svc_sweep', 'corp_invoice_run', 'bus_guarantee_run', 'wish_sweep', 'partner_remind'] loop
    begin execute format('select public.%I()', f) into n; v := v || jsonb_build_object(f, n);
    exception when others then v := v || jsonb_build_object(f, 'ERREUR ' || sqlerrm); raise warning 'sys_tick % : %', f, sqlerrm; end;                                  -- un service en panne n'arrête pas les autres
  end loop;
  delete from public.bus_holds where expires_at < now() - interval '1 hour';
  delete from public.sec_pin_unlocks where until < now() - interval '1 hour';
  delete from public.sec_logins l where first_at < now() - interval '90 days' and not exists (select 1 from auth.sessions s where s.id = l.session_id);
  insert into public.sys_runs (one, at, result) values (true, now(), v) on conflict (one) do update set at = excluded.at, result = excluded.result;
  perform set_config('transvia.tick', '', true);
  return v;
end;
$$;

create or replace function public.launch_state() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_run public.sys_runs;
begin
  perform public.pil_check(array['fondateur']);
  select * into v_run from public.sys_runs;
  return jsonb_build_object(
    'topup_fake', has_function_privilege('authenticated', 'public.wallet_topup_simulated(bigint)', 'execute'),
    'test_accounts', (select count(*) from auth.users where email like '%@essai.transvia.invalid'),
    'backup_at', (select max(created_at) from public.admin_log where action = 'sauvegarde'),
    'tick_at', v_run.at,
    'tick_errors', coalesce((select jsonb_agg(k || ' : ' || (v_run.result->>k)) from jsonb_object_keys(v_run.result) k where v_run.result->>k like 'ERREUR%'), '[]'),
    'my_devices', (select count(*) from public.push_devices where profile_id = auth.uid()),
    'admins', (select count(*) from public.profiles p join auth.users u on u.id = p.id where p.staff_role in ('admin', 'fondateur') and p.status = 'actif' and p.id <> auth.uid() and u.email not like '%@essai.transvia.invalid'),
    'identities', (select count(*) from public.identity_checks where status = 'en_attente'),
    'roles', (select count(*) from public.profile_roles where status = 'en_attente'),
    'tickets', (select count(*) from public.support_tickets where status = 'ouverte'),
    'sos', (select count(*) from public.sec_sos where status = 'ouverte'),
    'incidents', (select count(*) from public.sec_incidents where status = 'ouvert'),
    'closed', (select coalesce(jsonb_agg(service), '[]') from public.svc_closed()),
    -- Partenaires prêts à travailler, sans les comptes d'essai ni l'équipe Transvia.
    'partners', (select coalesce(jsonb_object_agg(role, n), '{}') from (
      select r.role, count(*) n from public.profile_roles r join public.profiles p on p.id = r.profile_id and p.status = 'actif' and p.staff_role is null join auth.users u on u.id = p.id
      where r.status = 'actif' and u.email not like '%@essai.transvia.invalid' and (select bool_and(s.state = 'fait') from public.partner_state(r.profile_id, r.role) s) group by r.role) x),
    'marks', (select coalesce(jsonb_object_agg(m.key, jsonb_build_object('at', m.done_at, 'note', m.note)), '{}') from public.launch_marks m));
end;
$$;

create or replace function public.launch_mark(p_key text, p_done boolean, p_note text default '') returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.pil_check(array['fondateur']);
  if p_done then
    insert into public.launch_marks (key, done_by, note) values (p_key, auth.uid(), left(trim(coalesce(p_note, '')), 200)) on conflict (key) do update set done_by = excluded.done_by, done_at = now(), note = excluded.note;
  else delete from public.launch_marks where key = p_key; end if;
  insert into public.admin_log (actor_id, action, detail) values (auth.uid(), 'ouverture', p_key || case when p_done then ' : fait' else ' : à refaire' end);
end;
$$;

alter table public.sys_runs enable row level security;
alter table public.launch_marks enable row level security;
revoke all on public.sys_runs, public.launch_marks from anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('launch_state', 'launch_mark') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
