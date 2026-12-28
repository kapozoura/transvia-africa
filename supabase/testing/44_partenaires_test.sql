-- Tests réels du Lot 49 (inscription guidée des partenaires).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;
create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000490' || n::text $$;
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
create function th.id(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-0000004920' || lpad(n::text, 2, '0'))::uuid $$;
-- Résumé lisible : « identite:fait pieces:a_faire … »
create function th.st(n int, r text) returns text language sql security definer as $$ select string_agg(step || ':' || state, ' ') from public.partner_state(th.u(n)::uuid, r::public.transvia_role) $$;
create function th.note(n int, r text, s text) returns text language sql security definer as $$ select note from public.partner_state(th.u(n)::uuid, r::public.transvia_role) where step = s $$;
create function th.remind() returns int language plpgsql security definer as $$ declare v int; begin perform set_config('request.jwt.claim.sub', '', false); perform set_config('transvia.tick', 'on', true); v := public.partner_remind(); perform set_config('transvia.tick', '', true); return v; end $$;
create function th.notifs(n int) returns bigint language sql security definer as $$ select count(*) from public.notifications where profile_id = th.u(n)::uuid and topic like 'aide-partenaire%' $$;
create function th.docs(n int, r text) returns void language sql security definer as $$ insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes) select th.u(n)::uuid, 'role', r, d, th.u(n) || '/' || gen_random_uuid() || '.jpg', 'image/jpeg', 1000 from public.role_catalog c, unnest(c.required_docs) d where c.role::text = r $$;
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'part' || n || '@test.ci', jsonb_build_object('full_name', 'Partenaire ' || n, 'phone', '+225072249000' || n) from generate_series(1, 9) n;
revoke execute on function th.remind(), th.go(text), th.docs(int, text) from public; grant execute on all functions in schema th to anon, authenticated; revoke execute on function th.remind(), th.go(text), th.docs(int, text) from anon, authenticated;
delete from public.partner_starts; update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid; update public.profiles set staff_role = 'croissance' where id = th.u(8)::uuid;
-- 1 compagnie ; 2 chauffeur VTC ; 3 coursier ; 4 point relais ; 5 loueur ; 6 chauffeur d'autocar ; 7 personne ; 8 croissance ; 9 admin.
set role authenticated;
select th.as_user(th.u(1));
select th.check_true((select count(*) from public.partner_mine()) = 0, 'aucune démarche au départ');
select public.partner_start('compagnie'); select public.partner_start('compagnie');
select th.check_true((select count(*) from public.partner_mine()) = 1, 'commencer deux fois ne crée qu''une démarche');
select th.check_true(th.st(1, 'compagnie') = 'identite:a_faire pieces:a_faire validation:a_faire espace:plus_tard vehicule:plus_tard controle:plus_tard lancement:plus_tard', 'départ : trois étapes à faire, le reste plus tard');
select th.check_true(th.note(1, 'compagnie', 'pieces') ~ 'Licence de transport' and th.note(1, 'compagnie', 'pieces') ~ 'Assurance', 'les pièces manquantes sont nommées');
select th.expect_error($$select public.request_role('compagnie', '{}')$$, '', 'demande refusée tant qu''il manque des pièces');
reset role;
insert into public.identity_checks (profile_id, doc_type, doc_number) values (th.u(1)::uuid, 'CNI', 'CI12345'); select th.docs(1, 'compagnie'); insert into public.documents (owner_id, subject, label, path, mime, size_bytes) values (th.u(1)::uuid, 'identite', 'Pièce d''identité (recto)', th.u(1) || '/id.jpg', 'image/jpeg', 1000);
select th.check_true(th.st(1, 'compagnie') like 'identite:attente pieces:fait validation:a_faire%', 'identité envoyée et pièces ajoutées');
set role authenticated; select th.as_user(th.u(1)); select public.request_role('compagnie', '{}');
select th.check_true(th.st(1, 'compagnie') like 'identite:attente pieces:fait validation:attente espace:plus_tard%', 'demande envoyée : chez Transvia');
reset role;
update public.profile_roles set status = 'refuse', reason = 'Licence illisible' where profile_id = th.u(1)::uuid;
select th.check_true(th.st(1, 'compagnie') ~ 'validation:refuse' and th.note(1, 'compagnie', 'validation') = 'Licence illisible', 'refus : le motif est rendu');
update public.documents set review = 'refuse' where owner_id = th.u(1)::uuid and label = 'Licence de transport';
select th.check_true(th.note(1, 'compagnie', 'pieces') = 'Licence de transport', 'une pièce refusée redevient à fournir');
update public.documents set review = 'accepte' where owner_id = th.u(1)::uuid; update public.identity_checks set status = 'verifie' where profile_id = th.u(1)::uuid; update public.profile_roles set status = 'actif', reason = null where profile_id = th.u(1)::uuid;
select th.check_true(th.st(1, 'compagnie') = 'identite:fait pieces:fait validation:fait espace:a_faire vehicule:a_faire controle:plus_tard lancement:plus_tard', 'validé : on ouvre l''espace');
select th.go($$insert into public.bus_companies (id, owner_id, name, phone) values (th.id(1), th.u(1)::uuid, 'Cie Partenaire', '+2250700000001')$$); select th.go($$insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) values (th.id(2), th.id(1), 'PA-1', 'Car', 50, false)$$);
select th.check_true(th.st(1, 'compagnie') ~ 'espace:fait vehicule:fait controle:a_faire lancement:plus_tard' and th.note(1, 'compagnie', 'controle') ~ 'Visite technique', 'autocar sans papiers : à la compagnie d''agir');
insert into public.documents (owner_id, subject, subject_ref, label, path, mime, size_bytes) select th.u(1)::uuid, 'vehicule', th.id(2)::text, d, th.u(1) || '/v' || gen_random_uuid(), 'image/jpeg', 1000 from unnest(array['Carte grise', 'Assurance', 'Visite technique']) d;
select th.check_true(th.st(1, 'compagnie') ~ 'controle:attente', 'papiers envoyés : chez Transvia');
select th.go($$update public.bus_vehicles set approved = true where id = th.id(2)$$);
select th.check_true(th.st(1, 'compagnie') ~ 'controle:fait lancement:a_faire', 'approuvé : publier le premier départ');
select th.go($$insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa, status) values (th.id(3), th.id(1), th.id(2), 'Abidjan', 'Bouaké', now() + interval '2 days', now() + interval '2 days 5 hours', 5000, 'programme')$$);
select th.check_true(th.st(1, 'compagnie') !~ 'a_faire|attente|plus_tard|refuse', 'compagnie : tout est prêt');

-- Autres métiers
insert into public.profile_roles (profile_id, role, status) values (th.u(2)::uuid, 'chauffeur_vtc', 'actif'), (th.u(3)::uuid, 'coursier', 'actif'), (th.u(4)::uuid, 'point_relais', 'actif'), (th.u(5)::uuid, 'loueur', 'actif'), (th.u(6)::uuid, 'chauffeur_autocar', 'actif');
select th.check_true(th.st(2, 'chauffeur_vtc') ~ 'vehicule:a_faire controle:plus_tard lancement:plus_tard$', 'VTC : voiture à ajouter');
select th.check_true(th.st(3, 'coursier') ~ 'espace:a_faire lancement:plus_tard$', 'coursier : profil avant la mise en ligne');
select th.go($$insert into public.colis_couriers (profile_id, city, zone, vehicle, plate) values (th.u(3)::uuid, 'Abidjan', 'Cocody', 'moto', 'AB-1')$$);
select th.check_true(th.st(3, 'coursier') ~ 'espace:fait lancement:a_faire$', 'coursier : passer en ligne');
select th.go($$update public.colis_couriers set online = true where profile_id = th.u(3)::uuid$$); select th.check_true(th.st(3, 'coursier') ~ 'lancement:fait$', 'coursier : lancé');
select th.go($$insert into public.colis_relays (owner_id, name, city, zone, address, hours, phone) values (th.u(4)::uuid, 'Boutique', 'Abidjan', 'Cocody', 'Rue 12 Cocody', '8h-18h', '+2250700000004')$$);
select th.check_true(th.st(4, 'point_relais') ~ 'espace:fait controle:attente$', 'point relais : boutique à valider');
select th.go($$update public.colis_relays set status = 'refuse', reason = 'Adresse floue' where owner_id = th.u(4)::uuid$$);
select th.check_true(th.st(4, 'point_relais') ~ 'controle:refuse$' and th.note(4, 'point_relais', 'controle') = 'Adresse floue', 'point relais refusé : motif rendu');
select th.check_true(th.st(5, 'loueur') ~ 'vehicule:a_faire controle:plus_tard$', 'loueur : annonce à publier');
select th.check_true(th.st(6, 'chauffeur_autocar') ~ 'employeur:a_faire$', 'chauffeur salarié : attend sa compagnie');
select th.go($$insert into public.bus_drivers (company_id, profile_id) values (th.id(1), th.u(6)::uuid)$$); select th.check_true(th.st(6, 'chauffeur_autocar') ~ 'employeur:fait$', 'chauffeur ajouté par sa compagnie');
select th.check_true((select count(*) = 12 and bool_and(n >= 4) from (select c.role, (select count(*) from public.partner_state(th.u(7)::uuid, c.role)) n from public.role_catalog c) x), 'les 12 métiers ont leurs étapes');

-- Tableau de l'équipe
set role authenticated; select th.as_user(th.u(9));
select th.check_true((select count(*) from public.partner_board() where profile_id = th.u(2)::uuid and phone = '+2250722490002' and email = 'part2@test.ci') = 1, 'l''admin voit le dossier et le numéro');
select th.check_true((select count(*) from public.partner_board() where profile_id = th.u(1)::uuid) = 0, 'un dossier fini n''est plus listé');
select th.as_user(th.u(8)); select th.expect_error('select * from public.partner_board()', '', 'une autre fonction de l''équipe ne voit pas les numéros');
select th.as_user(th.u(7)); select th.expect_error('select * from public.partner_board()', '', 'un client ne voit pas le tableau');
select th.expect_error('select * from public.partner_starts', 'permission denied', 'table fermée');
select th.expect_error($$select * from public.partner_state(th.u(1)::uuid, 'compagnie')$$, 'permission denied', 'on ne lit pas le dossier d''un autre');
select th.expect_error('select public.partner_remind()', 'permission denied', 'rappels fermés');
select th.as_user(null); set role anon; select th.expect_error($$select public.partner_start('compagnie')$$, 'permission denied', 'visiteur : connexion requise');
reset role;

-- Rappels : après 2 jours, deux au plus, jamais quand c'est à Transvia de répondre.
set role authenticated; select th.as_user(th.u(7)); select public.partner_start('loueur'); select th.as_user(th.u(4)); select public.partner_start('point_relais'); select th.as_user(th.u(1)); select public.partner_start('compagnie'); reset role;
select th.go($$update public.colis_relays set status = 'en_validation', reason = null where owner_id = th.u(4)::uuid$$); update public.profiles set id_verified = true where id = th.u(4)::uuid; select th.docs(4, 'point_relais');
select th.check_true(th.remind() = 0, 'pas de rappel le premier jour');
update public.partner_starts set created_at = now() - interval '3 days';
select th.check_true(th.remind() = 1 and th.notifs(7) = 1, 'un rappel à la personne qui doit agir');
select th.check_true(th.notifs(4) = 0, 'aucun rappel quand Transvia doit répondre'); select th.check_true(th.notifs(1) = 0, 'aucun rappel quand tout est prêt');
select th.check_true((select link from public.notifications where profile_id = th.u(7)::uuid and topic like 'aide-partenaire%') = '/partenaire/loueur', 'le rappel ouvre la bonne page');
select th.check_true(th.remind() = 0, 'pas deux rappels de suite');
update public.partner_starts set reminded_at = now() - interval '6 days'; select th.check_true(th.remind() = 1, 'deuxième rappel après 5 jours');
update public.partner_starts set reminded_at = now() - interval '60 days'; select th.check_true(th.remind() = 0, 'jamais plus de deux rappels');
set role authenticated; select th.as_user(th.u(7)); select public.partner_stop('loueur'); select th.check_true((select count(*) from public.partner_mine()) = 0, 'retirer une démarche'); reset role; select th.as_user(null);
select th.check_true((select public.sys_tick()->>'partner_remind') = '0' and (select public.sys_tick()->>'wish_sweep') is not null, 'tâche automatique : rappels ajoutés, les autres gardées');
select th.check_true((select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')) = 23, 'visiteur : toujours 23 fonctions');
do $$ begin raise notice '=== LOT 49 : TOUS LES CONTRÔLES PASSENT ==='; end $$;
