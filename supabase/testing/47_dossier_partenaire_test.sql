-- Tests réels du Lot 53 (fiche d'un partenaire).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000530' || n::text $$;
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
create function th.d(n int) returns jsonb language sql as $$ select public.dossier(th.u(n)::uuid) $$;
create function th.doc(n int, s text, r text, l text) returns uuid language sql security definer as $$ select id from public.documents where owner_id = th.u(n)::uuid and subject::text = s and subject_ref = r and label = l and replaced_at is null $$;
create function th.add(n int, s text, r text, l text) returns void language sql security definer as $$ insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes) values (th.u(n)::uuid, s::public.doc_subject, r, l, th.u(n) || '/' || gen_random_uuid(), 'image/jpeg', 1000) $$;
create function th.notif(n int, t text) returns bigint language sql security definer as $$ select count(*) from public.notifications where profile_id = th.u(n)::uuid and title like t $$;
grant execute on all functions in schema th to anon, authenticated; revoke execute on function th.go(text) from anon, authenticated, public;
-- 1 fondateur ; 2 finance ; 3 loueur ; 4 doublon ; 5 client.
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'dossier' || n || '@test.ci', jsonb_build_object('full_name', 'Dossier ' || n, 'phone', '+225072253000' || n) from generate_series(1, 5) n;
select th.go('update public.profiles set staff_role = null'); select th.go('update public.profiles set staff_role = ''fondateur'' where id = th.u(1)::uuid'); select th.go('update public.profiles set staff_role = ''finance'' where id = th.u(2)::uuid');
select th.add(3, 'identite', '', 'Pièce d''identité (recto)'), th.add(3, 'role', 'loueur', 'Carte grise'), th.add(3, 'role', 'loueur', 'Assurance'), th.add(3, 'role', 'loueur', 'Visite technique');
set role authenticated; select th.as_user(th.u(3)); select public.submit_identity('CNI', 'CI-778 899'); select public.request_role('loueur', '{}');
select th.expect_error('select th.d(3)', '', 'un partenaire n''ouvre pas la fiche'); select th.expect_error($$select public.dossier_accept(th.u(3)::uuid)$$, '', 'un partenaire ne se valide pas'); select th.expect_error('select seen_at from public.documents', 'permission denied', '« vu » caché à la personne');
select th.as_user(th.u(2)); select th.expect_error('select th.d(3)', '', 'la Finance n''ouvre pas les pièces'); select th.as_user(th.u(1));
select th.check_true(th.d(3)->>'phone' = '+2250722530003' and th.d(3)->'identity'->>'number' = 'CI-778 899' and jsonb_array_length(th.d(3)->'docs') = 4 and th.d(3)->'roles'->0->>'status' = 'en_attente', 'la fiche réunit tout');
select th.expect_error($$select public.dossier_accept(th.u(3)::uuid)$$, 'Ouvrez d''abord ces pièces', 'tout accepter sans avoir ouvert les pièces');
select public.doc_open(th.doc(3, 'identite', '', 'Pièce d''identité (recto)')); select public.doc_open(th.doc(3, 'role', 'loueur', 'Carte grise')); select public.doc_open(th.doc(3, 'role', 'loueur', 'Assurance'));
select th.expect_error($$select public.dossier_accept(th.u(3)::uuid)$$, 'Visite technique', 'la pièce pas ouverte est nommée');
-- Refuser une pièce
select th.expect_error($$select public.dossier_doc_refuse(th.doc(3, 'role', 'loueur', 'Visite technique'), 'non')$$, 'Expliquez', 'refus sans explication');
select public.dossier_doc_refuse(th.doc(3, 'role', 'loueur', 'Visite technique'), 'Photo floue'); select th.check_true(th.d(3)->'roles'->0->>'status' = 'refuse' and th.d(3)->'roles'->0->>'reason' = 'Visite technique : Photo floue', 'la demande est renvoyée avec le motif');
select th.check_true(th.d(3)->'identity'->>'status' = 'en_attente', 'l''identité n''est pas touchée'); select th.check_true(th.notif(3, 'Document refusé : Visite technique') = 1, 'la personne est prévenue'); reset role; select th.check_true((select link from public.notifications where profile_id = th.u(3)::uuid and title like 'Document refusé%') = '/partenaire/loueur', 'le lien ouvre la page du métier'); set role authenticated;
select th.expect_error($$select public.dossier_doc_refuse(th.doc(3, 'role', 'loueur', 'Visite technique'), 'Photo floue')$$, 'déjà refusée', 'refuser deux fois');
select th.as_user(th.u(3)); select th.expect_error($$select public.request_role('loueur', '{}')$$, 'Visite technique', 'il faut refaire la pièce refusée'); reset role; update public.documents set replaced_at = now() where id = th.doc(3, 'role', 'loueur', 'Visite technique'); select th.add(3, 'role', 'loueur', 'Visite technique'); set role authenticated; select public.request_role('loueur', '{}');
select th.as_user(th.u(1)); select th.expect_error($$select public.dossier_accept(th.u(3)::uuid)$$, 'Visite technique', 'la nouvelle pièce doit être ouverte aussi'); select public.doc_open(th.doc(3, 'role', 'loueur', 'Visite technique'));
-- Véhicules : complet, et incomplet
reset role; select th.go('insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status) select (''00000000-0000-0000-0000-00000053200'' || n)::uuid, th.u(3)::uuid, (enum_range(null::public.rental_kind))[1], ''DO-'' || n, ''Berline'', ''Abidjan'', ''Cocody'', 20000, 50000, ''en_validation'' from generate_series(1, 2) n');
select th.add(3, 'vehicule', '00000000-0000-0000-0000-000000532001', l) from unnest(array['Carte grise', 'Assurance', 'Visite technique']) l; set role authenticated;
select th.check_true((select v->'missing' <> 'null' from jsonb_array_elements(th.d(3)->'vehicles') v where v->>'plate' = 'DO-2'), 'papiers manquants du véhicule'); select th.expect_error($$select public.dossier_accept(th.u(3)::uuid)$$, 'Ouvrez d''abord', 'les papiers du véhicule doivent être ouverts');
select public.doc_open(th.doc(3, 'vehicule', '00000000-0000-0000-0000-000000532001', l)) from unnest(array['Carte grise', 'Assurance', 'Visite technique']) l;
-- Doublons
reset role; insert into public.identity_checks (profile_id, doc_type, doc_number) values (th.u(4)::uuid, 'CNI', 'ci778899'); set role authenticated; select th.check_true((select a->>'other_name' = 'Dossier 4' from jsonb_array_elements(th.d(3)->'alerts') a where a->>'kind' = 'piece'), 'même pièce sur un autre compte, écrite autrement'); select th.expect_error($$select public.dossier_accept(th.u(3)::uuid)$$, 'ressemble', 'doublon : pas de validation d''un seul geste');
reset role; delete from public.identity_checks where profile_id = th.u(4)::uuid; select th.go('update public.profiles set phone = ''07 22 53 00 03'' where id = th.u(4)::uuid'); set role authenticated; select th.check_true(th.d(3)->'alerts'->0->>'kind' = 'telephone', 'même téléphone signalé');
reset role; select th.go('insert into public.fret_trucks (owner_id, plate, model, truck_type, volume_m3, payload_kg) select th.u(4)::uuid, ''do 1'', ''Benne'', (enum_range(null::public.fret_truck_type))[1], 20, 8000'); set role authenticated; select th.expect_error($$select public.dossier_accept(th.u(3)::uuid)$$, 'ressemble', 'même plaque : arrêt'); reset role; select th.go('delete from public.fret_trucks where owner_id = th.u(4)::uuid'); set role authenticated;
-- Tout accepter
select th.check_true(public.dossier_accept(th.u(3)::uuid) like 'identité, %, DO-1', 'tout accepter : identité, rôle, véhicule complet'); select th.check_true((th.d(3)->>'verified')::boolean and th.d(3)->'roles'->0->>'status' = 'actif', 'dossier validé');
select th.check_true((select bool_and(case v->>'plate' when 'DO-1' then v->>'state' = 'publiee' else v->>'state' = 'en_validation' end) from jsonb_array_elements(th.d(3)->'vehicles') v), 'le véhicule sans papiers reste en attente'); select th.expect_error($$select public.dossier_accept(th.u(3)::uuid)$$, 'Rien n''attend', 'une deuxième fois');
select th.expect_error($$select public.dossier_doc_refuse(th.doc(3, 'identite', '', 'Pièce d''identité (recto)'), 'Photo floue')$$, 'déjà vérifiée', 'identité déjà vérifiée');
-- Notes et historique
select th.expect_error($$select public.dossier_note(th.u(3)::uuid, ' ')$$, 'Écrivez', 'note vide'); select public.dossier_note(th.u(3)::uuid, 'Appelé, rappeler jeudi'); select th.check_true(th.d(3)->'history'->0->>'detail' = 'Appelé, rappeler jeudi' and th.d(3)->'history'->0->>'who' = 'Dossier 1', 'note dans l''historique');
select th.check_true((select count(*) >= 5 and bool_and(h->>'action' <> 'document consulté') from jsonb_array_elements(th.d(3)->'history') h), 'historique des décisions'); select th.expect_error($$select public.dossier(gen_random_uuid())$$, 'introuvable', 'personne inconnue');
select th.as_user(th.u(5)); select th.expect_error($$select * from public.dossier_alerts(th.u(3)::uuid)$$, 'permission denied', 'alertes internes'); select th.expect_error($$select public.dossier_note(th.u(3)::uuid, 'test')$$, '', 'note par un client'); select th.expect_error($$select public.dossier_doc_refuse(gen_random_uuid(), 'Photo floue')$$, '', 'refus par un client');
select th.as_user(null); set role anon; select th.expect_error($$select public.dossier(th.u(3)::uuid)$$, 'permission denied', 'visiteur'); reset role;
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 25, 'visiteur : toujours 25 fonctions');
do $$ begin raise notice '=== LOT 53 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
