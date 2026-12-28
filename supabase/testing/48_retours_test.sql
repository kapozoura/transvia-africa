-- Tests réels du Lot 54 (retours et pannes).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000540' || n::text $$;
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
create function th.go(p text) returns void language plpgsql security definer as $$ begin set local session_replication_role = replica; execute p; set local session_replication_role = origin; end $$;
create function th.err(p text) returns bigint language plpgsql security definer as $$ declare v bigint; begin execute 'select ' || p || ' from public.app_errors' into v; return v; end $$;
create function th.q(p text) returns text language plpgsql security definer as $$ declare v text; begin execute p into v; return v; end $$;
grant execute on all functions in schema th to anon, authenticated; revoke execute on function th.go(text) from anon, authenticated, public;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'retour' || n || '@test.ci', jsonb_build_object('full_name', 'Retour ' || n, 'phone', '+225072254000' || n) from generate_series(1, 4) n;
select th.go('update public.profiles set staff_role = null'); select th.go('update public.profiles set staff_role = ''fondateur'' where id = th.u(1)::uuid'); select th.go('update public.profiles set staff_role = ''finance'' where id = th.u(2)::uuid'); select th.go('delete from public.app_errors');
-- Pannes
set role anon; select th.as_user(null); select public.err_report('page', '/wallet/paiement/3f2504e0-4f89-41d3-9a0c-0305e82c3301?token=abc', 'Erreur pour awa@test.ci au 07 01 02 03 04 jeton eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9', 'Chrome sur Android');
select th.check_true(th.q('select page || ''|'' || message from public.app_errors') = '/wallet/paiement/[id]|Erreur pour [email] au [numéro] jeton [jeton]', 'ni identifiant, ni e-mail, ni numéro, ni jeton gardé');
select public.err_report('page', '/wallet/paiement/aaaaaaaa-4f89-41d3-9a0c-0305e82c3301', 'Erreur pour yao@test.ci au 05 01 02 03 04 jeton abcdefghijklmnopqrstuvwxyz0123', 'Safari sur iPhone'); select th.check_true(th.err('count(*)') = 1 and th.err('max(hits)') = 2, 'même panne : un seul compteur');
select public.err_report('pirate', '/x', 'message'), public.err_report('page', 'https://mal.com', 'message'), public.err_report('page', '/x', 'a'), public.err_report(null, null, null); select th.check_true(th.err('count(*)') = 1, 'appels sans sens ignorés');
select th.check_true(th.q($$select count(*) from public.notifications where profile_id = th.u(1)::uuid and title = 'Panne sur le site'$$) = '1', 'l''équipe est prévenue');
select public.err_report('script', '/robot', 'panne ' || chr(65 + n % 26) || chr(65 + n / 26)) from generate_series(1, 150) n; select th.check_true(th.err('count(*)') = 100, 'cent pannes nouvelles par heure au plus');
select th.expect_error('select * from public.app_errors', 'permission denied', 'liste fermée au visiteur'); select th.expect_error('select public.err_board()', 'permission denied', 'tableau fermé au visiteur');
set role authenticated; select th.as_user(th.u(3)); select public.err_report('script', '/robot', 'panne BA'); select th.expect_error('select public.err_board()', '', 'tableau fermé au client'); select th.expect_error('select public.err_fix(1)', '', 'client : ne règle rien');
select th.as_user(th.u(2)); select th.expect_error('select public.err_board()', '', 'Finance : non'); select th.as_user(th.u(1)); select th.check_true(jsonb_array_length(public.err_board()->'errors') = 60 and public.err_board()->'errors'->0->>'who' = 'Retour 3', 'le Fondateur voit la dernière, avec la personne');
select public.err_fix((public.err_board()->'errors'->0->>'id')::bigint); select th.check_true(th.err('count(*) filter (where fixed_at is not null)') = 1, 'marquée réglée'); select public.err_report('script', '/robot', 'panne BA'); select th.check_true(th.err('count(*) filter (where fixed_at is not null)') = 0, 'elle revient si elle se reproduit');
-- Signalements
select th.as_user(th.u(3)); select th.expect_error($$select public.sup_bug('grave', 'Le bouton ne marche pas', '/vtc')$$, 'Dites-nous', 'gravité inconnue'); select th.expect_error($$select public.sup_bug('bloque', 'court', '/vtc')$$, 'Message de 10', 'message trop court');
select th.expect_error($$select public.sup_bug('bloque', 'Le bouton ne marche pas', '/vtc', null, th.u(4) || '/a.jpg')$$, 'Capture introuvable', 'capture d''un autre'); select th.expect_error($$select public.sup_bug('bloque', 'Le bouton ne marche pas', '/vtc', null, th.u(3) || '/a.jpg')$$, 'Capture introuvable', 'capture jamais envoyée');
reset role; insert into storage.objects (bucket_id, name) values ('documents', th.u(3) || '/00000000-0000-0000-0000-0000000054aa.jpg'); set role authenticated;
select th.check_true(public.sup_bug('bloque', 'Le bouton Payer ne marche pas', '/autocar/3f2504e0-4f89-41d3-9a0c-0305e82c3301', 'Chrome sur Android', th.u(3) || '/00000000-0000-0000-0000-0000000054aa.jpg') like 'AID-%', 'signalé'); select th.check_true((select category = 'probleme' and level = 'bloque' and page = '/autocar/[id]' and device = 'Chrome sur Android' from public.support_tickets where profile_id = th.u(3)::uuid), 'page, appareil et gravité joints');
create function pg_temp.t() returns uuid language sql as $$ select id from public.support_tickets where level = 'bloque' limit 1 $$; select th.check_true(public.sup_shot(pg_temp.t()) like th.u(3) || '/%', 'l''auteur revoit sa capture'); create temp table tk as select pg_temp.t() id;
select th.as_user(th.u(1)); select th.check_true(public.sup_shot((select id from tk)) is not null, 'l''équipe voit la capture'); select th.as_user(th.u(4)); select th.expect_error(format('select public.sup_shot(%L)', (select id from tk)), 'Capture introuvable', 'un autre ne la voit pas');
select th.as_user(th.u(1)); select th.check_true((select (x->>'bugs')::int = 1 and not (x->>'topped')::boolean from jsonb_array_elements(public.err_board()->'testers') x where x->>'who' = 'Retour 3'), 'suivi de la personne'); select th.check_true(not exists (select 1 from jsonb_array_elements(public.err_board()->'testers') x where x->>'who' in ('Retour 1', 'Retour 2')), 'l''équipe n''est pas dans la liste');
set role anon; select th.as_user(null); select th.expect_error($$select public.sup_bug('genant', 'La page est vide chez moi', '/')$$, 'Indiquez votre nom', 'visiteur : nom et contact'); select th.check_true(public.sup_bug('genant', 'La page est vide chez moi', '/', 'Safari sur iPhone', null, 'Yao', '0709080706') like 'AID-%', 'visiteur : signalé'); reset role;
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 27, 'visiteur : 27 fonctions, deux de plus');
do $$ begin raise notice '=== LOT 54 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
