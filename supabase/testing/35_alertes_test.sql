-- Tests réels du Lot 37 (alertes sur l'appareil).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000370' || n::text $$;
create function th.as_user(p_uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(p_uid, ''), false);
  perform set_config('request.jwt.claim.role', case when p_uid is null then 'anon' else 'authenticated' end, false);
end $$;
create function th.expect_error(p_sql text, p_pattern text, p_label text) returns void language plpgsql as $$
begin
  begin execute p_sql;
  exception when others then
    if sqlerrm ilike '%' || p_pattern || '%' then raise notice 'OK   % (erreur attendue : %)', p_label, sqlerrm; return; end if;
    raise exception 'ECHEC % : erreur inattendue "%"', p_label, sqlerrm;
  end;
  raise exception 'ECHEC % : aucune erreur levée', p_label;
end $$;
create function th.check_true(p_cond boolean, p_label text) returns void language plpgsql as $$
begin if p_cond is not true then raise exception 'ECHEC %', p_label; end if; raise notice 'OK   %', p_label; end $$;
grant execute on all functions in schema th to anon, authenticated;
create function th.sess(n int) returns void language plpgsql as $$ begin perform th.as_user(th.u(n)); perform set_config('request.jwt.claims', jsonb_build_object('sub', th.u(n), 'session_id', 'bbbbbbbb-0000-0000-0000-00000000000' || n)::text, false); end $$;
create function th.ep(n int) returns text language sql immutable as $$ select 'https://fcm.googleapis.com/fcm/send/appareil-' || n $$;
create function th.save(p_ep text) returns void language sql as $$ select public.push_save(p_ep, repeat('B', 87), repeat('a', 22), 'en') $$;
-- Dernier ticket envoyé au site.
create function th.ticket() returns text language sql security definer as $$ select body->>'ticket' from net.calls order by id desc limit 1 $$;
create function th.calls() returns bigint language sql security definer as $$ select count(*) from net.calls $$;
create function th.n(p text) returns bigint language plpgsql security definer as $$ declare v bigint; begin execute 'select count(*) from ' || p into v; return v; end $$;
grant execute on all functions in schema th to anon, authenticated;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'alerte' || n || '@test.ci', jsonb_build_object('full_name', 'Alerte ' || n, 'phone', '+225072255777' || n) from generate_series(1, 3) n;
insert into auth.sessions (id, user_id) select ('bbbbbbbb-0000-0000-0000-00000000000' || n)::uuid, th.u(n)::uuid from generate_series(1, 3) n;
delete from net.calls;

-- Clés
select public.push_sweep(); select th.check_true(th.calls() = 1, 'sans clés, la tâche réveille le site');
select th.check_true((select url = 'https://transvia-africa.vercel.app/api/alertes' and body ? 'ticket' from net.calls), 'adresse et ticket');
set role anon; select th.as_user(null);
select th.expect_error('select public.push_take(''faux'')', 'Accès refusé', 'faux ticket');
create temp table r as select public.push_take(th.ticket()) as j;
select th.expect_error('select public.push_take(th.ticket())', 'Accès refusé', 'ticket utilisé une seule fois');
select th.check_true((select j->'keys' = 'null'::jsonb from r), 'clés à créer');
select th.expect_error(format('select public.push_setup(%L, ''x'', ''y'')', (select j->>'ticket' from r)), 'Clés invalides', 'clés contrôlées');
select public.push_setup((select j->>'ticket' from r), repeat('P', 87), repeat('S', 43));
select th.expect_error('select * from public.push_keys', 'permission denied', 'clé secrète illisible (visiteur)');
select th.expect_error('select public.push_state()', 'permission denied', 'état : pas pour un visiteur');

-- Appareils
set role authenticated; select th.sess(1);
select th.expect_error('select * from public.push_keys', 'permission denied', 'clé secrète illisible (connecté)');
select th.expect_error('select * from public.push_devices', 'permission denied', 'appareils illisibles');
select th.expect_error('select public.push_take(''x'')', 'permission denied', 'prise des alertes : pas pour un compte');
select th.expect_error('select public.push_wake()', 'permission denied', 'réveil interdit');
select th.expect_error('select public.push_ticket()', 'permission denied', 'ticket interdit');
select th.check_true(public.push_state()->>'key' = repeat('P', 87) and not public.push_state() ? 'private' and (public.push_state()->>'devices')::int = 0, 'clé publique seulement');
select th.expect_error('select public.push_test()', 'Activez', 'essai sans appareil');
select th.expect_error(format('select th.save(%L)', e), 'ne permet pas', 'adresse refusée : ' || e) from unnest(array['https://localhost/x', 'http://fcm.googleapis.com/x', 'https://fcm.googleapis.com.pirate.com/x', 'https://a@pirate.com/x', 'https://fcm.googleapis.com:8080/x', 'https://169.254.169.254/x']) e;
select th.save(th.ep(1)); select th.save(th.ep(1));
select th.save('https://web.push.apple.com/abc');
select th.check_true((public.push_state()->>'devices')::int = 2, 'deux appareils, sans doublon');
select public.push_drop('https://web.push.apple.com/abc');
select th.sess(2); select public.push_drop(th.ep(1)); select th.check_true(th.n('public.push_devices') = 1, 'on ne coupe pas l''appareil d''un autre'); select th.save(th.ep(2));

-- Envoi
reset role; delete from net.calls;
do $$ begin for i in 1..3 loop perform public.notif_send(th.u(1)::uuid, 'vtc:' || i, 'Votre chauffeur est arrivé', 'A → B', '/vtc'); end loop; perform public.notif_send(th.u(3)::uuid, 'vtc:9', 'x', 'y', '/vtc'); end $$;
select th.check_true(th.calls() = 1 and th.n('public.push_jobs') = 3, 'un seul réveil par opération, rien sans appareil');
do $$ begin perform public.notif_send(th.u(1)::uuid, 'vtc:1', 'Course démarrée', 'A → B', '/vtc'); end $$;
select th.check_true(th.n('public.push_jobs') = 3, 'une étape remplacée ne part pas deux fois');
set role anon; select th.as_user(null); drop table r; create temp table r as select public.push_take(th.ticket()) as j;
select th.check_true((select jsonb_array_length(j->'jobs') = 3 and j->'keys'->>'private' = repeat('S', 43) and j->'jobs'->0->>'lang' = 'en' and (j->'jobs'->0->>'unread')::int = 3 and (j->'jobs'->0->>'ttl')::int = 900 from r), 'alertes prises avec leur langue');
select public.push_done((select j->>'ticket' from r), array[(select (j->'jobs'->0->>'id')::bigint from r), (select (j->'jobs'->1->>'id')::bigint from r)], '{}');
select th.check_true(th.n('public.push_jobs') = 1 and th.n('public.push_devices where last_ok_at is not null') = 1, 'envoyées : retirées ; échec : gardée');
reset role; select th.check_true(public.push_sweep() = 0, 'pas de nouvel essai avant 2 minutes');
update public.push_jobs set taken_at = now() - interval '3 minutes'; select th.check_true(public.push_sweep() = 1, 'puis nouvel essai');
update public.push_jobs set tries = 3; select public.push_sweep(); select th.check_true(th.n('public.push_jobs') = 0, 'abandon après trois essais');
do $$ begin perform public.notif_send(th.u(1)::uuid, 'colis:1', 'Colis arrivé', 'x', '/colis'); end $$;
set role authenticated; select th.sess(1); select public.notif_read(null); reset role; set role anon; select th.as_user(null); drop table r; create temp table r as select public.push_take(th.ticket()) as j;
select th.check_true((select jsonb_array_length(j->'jobs') = 0 from r), 'notification déjà lue : pas d''alerte'); reset role; select public.push_sweep();

-- Un appareil change de compte ; déconnexion
do $$ begin perform public.notif_send(th.u(1)::uuid, 'colis:2', 'Secret de 1', 'x', '/colis'); end $$; select th.check_true(th.n('public.push_jobs') = 1, 'alerte prête pour l''ancien compte');
set role authenticated; select th.sess(2); select th.save(th.ep(1)); reset role;
select th.check_true(th.n('public.push_jobs') = 0, 'appareil passé à un autre compte : rien de l''ancien n''y part');
select th.as_user(null);
do $$ begin perform public.notif_send(th.u(2)::uuid, 'colis:3', 'Pour 2', 'x', '/colis'); end $$; select th.check_true(th.n('public.push_jobs') = 2, 'deux appareils prévenus');
delete from auth.sessions where user_id = th.u(2)::uuid;
set role anon; select th.as_user(null); drop table r; create temp table r as select public.push_take(th.ticket()) as j; select th.check_true((select jsonb_array_length(j->'jobs') = 0 from r), 'déconnecté : plus aucune alerte');
reset role; select public.push_sweep(); select th.check_true(th.n('public.push_devices') = 0, 'appareil oublié');

-- Appareil disparu, essai, nuit
set role authenticated; select th.sess(1); select th.save(th.ep(1)); select public.push_test(); select th.expect_error('select public.push_test()', 'Attendez', 'un essai toutes les 30 secondes');
set role anon; select th.as_user(null); drop table r; create temp table r as select public.push_take(th.ticket()) as j; select th.check_true((select j->'jobs'->0->>'title' = 'Alerte d''essai' from r), 'essai envoyé');
select public.push_done((select j->>'ticket' from r), '{}', array[(select (j->'jobs'->0->>'id')::bigint from r)]); select th.check_true(th.n('public.push_devices') = 0, 'appareil disparu : retiré');
set role authenticated; select th.sess(1); select public.push_night(false); select th.check_true(not (public.push_state()->>'night_quiet')::boolean, 'calme la nuit coupé'); reset role;
select th.check_true(public.push_not_before('vtc:1', '/vtc', true) = now() and public.push_not_before('document:1', '/documents', false) = now(), 'course jamais retardée, réglage respecté');
select th.check_true((select case when extract(hour from now() at time zone 'Africa/Abidjan') between 7 and 21 then t = now() else extract(hour from t at time zone 'Africa/Abidjan') = 7 and t > now() and t < now() + interval '10 hours' end from (select public.push_not_before('document:1', '/documents', true) as t) x), 'document : 7 h du matin');
-- Limite d'appareils et panne
set role authenticated; select th.sess(1); select th.save(th.ep(n)) from generate_series(1, 9) n; select th.save(th.ep(10 + n)) from generate_series(0, 4) n; select th.check_true((public.push_state()->>'devices')::int = 10, 'dix appareils au plus'); reset role;
select th.as_user(null); alter table public.push_jobs rename to push_jobs_x; do $$ begin perform public.notif_send(th.u(1)::uuid, 'colis:9', 'Panne', 'x', '/colis'); end $$; alter table public.push_jobs_x rename to push_jobs;
select th.check_true((select count(*) = 1 from public.notifications where topic = 'colis:9'), 'une panne des alertes ne bloque rien');
select th.check_true((select count(*) = 19 from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute') and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')), 'visiteurs : trois fonctions de plus, à ticket');
do $$ begin raise notice '=== LOT 37 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
