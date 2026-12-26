-- Tests réels du Lot 9 (Documents).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000091' || n::text $$;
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
begin
  if p_cond is not true then raise exception 'ECHEC %', p_label; end if;
  raise notice 'OK   %', p_label;
end $$;
create table th.ids (k text primary key, v uuid);
grant all on th.ids to anon, authenticated;
create function th.keep(p_k text, p_v uuid) returns void language sql security definer as $$ insert into th.ids values (p_k, p_v) $$;
create function th.id(p_k text) returns uuid language sql security definer as $$ select v from th.ids where k = p_k $$;
create function th.bal(n int) returns bigint language sql security definer as $$ select balance_fcfa from public.wallets where profile_id = th.u(n)::uuid $$;
grant execute on all functions in schema th to anon, authenticated;

-- 1 Usager, 2 Autre usager, 8 finance (équipe non modératrice), 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'd' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507500000' || n)
from (values (1,'Usager A'),(2,'Usager B'),(8,'Finance'),(9,'Admin9')) v(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
update public.profiles set staff_role = 'finance' where id = th.u(8)::uuid;
-- envoie un fichier dans son dossier et l'enregistre, comme le site
create function th.up(p_n int, p_subject text, p_ref text, p_label text) returns uuid language plpgsql as $$
declare v_path text := th.u(p_n) || '/' || gen_random_uuid() || '.jpg';
begin
  insert into storage.objects (bucket_id, name, metadata) values ('documents', v_path, '{"mimetype":"image/jpeg","size":1234}');
  return public.doc_register(p_subject::doc_subject, p_ref, p_label, v_path);
end $$;
grant execute on all functions in schema th to anon, authenticated;

select th.check_true((select not public and file_size_limit = 10485760 and not 'text/html' = any(allowed_mime_types) from storage.buckets where id = 'documents'), 'espace privé, 10 Mo, photos et PDF seulement');
set role authenticated;

-- ===== Stockage =====
select th.as_user(th.u(1));
select th.expect_error(format($q$insert into storage.objects (bucket_id, name) values ('documents', %L)$q$, th.u(2) || '/' || gen_random_uuid() || '.jpg'), 'row-level security', 'envoi dans le dossier d''un autre refusé');
select th.expect_error(format($q$insert into storage.objects (bucket_id, name) values ('documents', %L)$q$, th.u(1) || '/page.html'), 'row-level security', 'nom ou type de fichier non prévu refusé');
select th.expect_error($q$select public.submit_identity('CNI', 'CI-DOC-1')$q$, 'Ajoutez d''abord la photo', 'identité sans photo refusée');
select th.expect_error(format($q$select public.doc_register('identite', '', 'Pièce d''identité (recto)', %L)$q$, th.u(1) || '/rien.jpg'), 'Fichier introuvable', 'enregistrement sans fichier refusé');
select th.expect_error($q$select th.up(1, 'identite', '', 'Selfie')$q$, 'Document inconnu', 'libellé inconnu refusé');
select th.keep('d1', th.up(1, 'identite', '', 'Pièce d''identité (recto)'));
select th.check_true((select count(*) from storage.objects) = 1, 'le propriétaire voit son fichier');
select th.expect_error($q$select path from public.documents$q$, 'permission denied', 'chemin du fichier non exposé');
update storage.objects set name = 'x'; delete from storage.objects;
select th.check_true((select count(*) from storage.objects) = 1, 'fichier ni modifiable ni supprimable');
select public.submit_identity('CNI', 'CI-DOC-1');

-- ===== Confidentialité =====
select th.as_user(th.u(2));
select th.check_true((select count(*) from storage.objects) = 0 and (select count(*) from public.documents) = 0, 'un autre usager ne voit rien');
select th.expect_error(format($q$select public.doc_open(%L)$q$, th.id('d1')), 'introuvable', 'un autre usager n''ouvre pas le document');
select th.expect_error(format($q$select public.doc_register('identite', '', 'Pièce d''identité (recto)', %L)$q$, (select th.u(1) || '/x.jpg')), 'Fichier introuvable', 'on n''enregistre pas le fichier d''un autre');
select th.as_user(th.u(8));
select th.check_true((select count(*) from storage.objects) = 0 and (select count(*) from public.documents) = 0, 'équipe finance : pas d''accès aux pièces');
select th.as_user(th.u(9));
select th.check_true((select count(*) from storage.objects) = 1 and public.doc_open(th.id('d1')) like th.u(1) || '/%', 'le modérateur ouvre la pièce');
select th.check_true((select count(*) from public.admin_log where action = 'document consulté' and target_profile_id = th.u(1)::uuid) = 1, 'consultation par l''équipe journalisée');
select public.decide_identity(th.u(1)::uuid, 'verifie', null);

-- ===== Rôles =====
select th.as_user(th.u(1));
select th.expect_error($q$select th.up(1, 'identite', '', 'Pièce d''identité (recto)')$q$, 'déjà vérifiée', 'pièce vérifiée : plus remplaçable');
select th.expect_error($q$select public.request_role('loueur', array['Carte grise','Assurance','Visite technique'])$q$, 'Fichiers manquants', 'cocher ne suffit plus : fichiers exigés');
select th.expect_error($q$select th.up(1, 'role', 'loueur', 'Permis C')$q$, 'inconnu pour ce rôle', 'pièce étrangère au rôle refusée');
select th.up(1, 'role', 'loueur', l) from unnest(array['Carte grise','Assurance']) l;
select th.expect_error($q$select public.request_role('loueur', '{}')$q$, 'manquants : Visite technique', 'pièce manquante nommée');
select th.up(1, 'role', 'loueur', 'Visite technique');
select public.request_role('loueur', '{}');
select th.as_user(th.u(9)); select public.decide_role(th.u(1)::uuid, 'loueur', 'actif', null);

-- ===== Véhicules =====
select th.as_user(th.u(1));
select th.keep('v', public.rental_add_vehicle('voiture','CI 9 DO','Yaris','Abidjan','Cocody','',false,20000,0,true,null));
select th.as_user(th.u(2));
select th.expect_error(format($q$select th.up(2, 'vehicule', %L, 'Carte grise')$q$, th.id('v')), 'Véhicule introuvable', 'papiers sur le véhicule d''un autre refusés');
select th.expect_error($q$select th.up(2, 'vehicule', 'abc', 'Carte grise')$q$, 'Véhicule introuvable', 'référence invalide refusée');
select th.as_user(th.u(9));
select th.expect_error(format($q$select public.rental_decide_vehicle(%L, true)$q$, th.id('v')), 'fichiers manquants', 'l''équipe ne publie pas un véhicule sans papiers');
select public.rental_decide_vehicle(th.id('v'), false, 'Papiers absents');
select th.as_user(th.u(1));
select public.rental_add_vehicle('voiture','CI 9 DO','Yaris','Abidjan','Cocody','',false,20000,0,true,null);
select th.up(1, 'vehicule', th.id('v')::text, l) from unnest(array['Carte grise','Assurance','Visite technique']) l;
select th.up(1, 'vehicule', th.id('v')::text, 'Assurance');
select th.check_true((select count(*) filter (where replaced_at is null) = 3 and count(*) = 4 from public.documents where subject = 'vehicule'), 'remplacement : une pièce courante, l''ancienne conservée');
select th.as_user(th.u(9)); select public.rental_decide_vehicle(th.id('v'), true);
select th.check_true((select status = 'publiee' from public.rental_vehicles where id = th.id('v')), 'véhicule publié avec ses papiers');

-- ===== Autres véhicules : même garde-fou =====
reset role;
do $$ declare a uuid; b uuid; begin
  insert into public.vtc_vehicles (owner_id, plate, model) values (th.u(1)::uuid, 'DOC VTC', 'X') returning id into a;
  insert into public.fret_trucks (owner_id, plate, model, truck_type, volume_m3, payload_kg) values (th.u(1)::uuid, 'DOC FRET', 'X', 'semi', 10, 5000) returning id into b;
  perform th.keep('vt', a); perform th.keep('fr', b);
end $$;
set role authenticated; select th.as_user(th.u(9));
select th.expect_error(format($q$select public.vtc_approve_vehicle(%L, true)$q$, th.id('vt')), 'fichiers manquants', 'VTC sans papiers refusé');
select th.expect_error(format($q$select public.fret_approve_truck(%L, true)$q$, th.id('fr')), 'fichiers manquants', 'camion sans papiers refusé');
select th.as_user(th.u(1)); select th.up(1, 'vehicule', th.id('vt')::text, l) from unnest(array['Carte grise','Assurance','Visite technique']) l;
select th.as_user(th.u(9)); select public.vtc_approve_vehicle(th.id('vt'), true);
select th.check_true((select approved from public.vtc_vehicles where id = th.id('vt')), 'VTC approuvé avec ses papiers');

reset role; set role anon; select th.as_user(null);
select th.expect_error($q$select id from public.documents$q$, 'permission denied', 'anonyme : documents illisibles');
select th.check_true((select count(*) from storage.objects) = 0, 'anonyme : aucun fichier visible');
select th.check_true((select count(*) from public.colis_track('X')) = 0 and (select count(*) from public.tp_lines) >= 0, 'pages publiques toujours ouvertes');
reset role;
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 9 PASSENT ==='; end $$;
