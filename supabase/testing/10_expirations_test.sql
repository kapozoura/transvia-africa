-- Tests réels du Lot 10 (Expirations).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000101' || n::text $$;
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

-- 1 Chauffeur/loueur, 2 Client, 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'exp' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507600000' || n)
from (values (1,'Pro A'),(2,'Client A'),(9,'Admin10')) v(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
create function th.up(p_n int, p_subject text, p_ref text, p_label text, p_exp date default null) returns uuid language plpgsql as $$
declare v_path text := th.u(p_n) || '/' || gen_random_uuid() || '.jpg';
begin
  insert into storage.objects (bucket_id, name, metadata) values ('documents', v_path, '{"mimetype":"image/jpeg","size":1234}');
  return public.doc_register(p_subject::doc_subject, p_ref, p_label, v_path, p_exp);
end $$;
create function th.exp(p_id uuid, p_date date) returns void language sql security definer as $$ update public.documents set expires_on = p_date where id = p_id $$;
grant execute on all functions in schema th to anon, authenticated;
set role authenticated;

-- Identités et dépôt avec dates
select th.as_user(th.u(1)); select th.up(1, 'identite', '', 'Pièce d''identité (recto)'); select public.submit_identity('CNI','CI-EXP-1');
select th.as_user(th.u(2)); select th.up(2, 'identite', '', 'Pièce d''identité (recto)'); select public.submit_identity('CNI','CI-EXP-2');
select public.wallet_topup_simulated(100000);
select th.as_user(th.u(9)); select public.decide_identity(th.u(1)::uuid,'verifie',null); select public.decide_identity(th.u(2)::uuid,'verifie',null);
select th.as_user(th.u(1));
select th.expect_error($q$select th.up(1,'role','chauffeur_vtc','Permis de conduire')$q$, 'date de fin', 'permis sans date refusé');
select th.expect_error($q$select th.up(1,'role','chauffeur_vtc','Permis de conduire', current_date - 1)$q$, 'déjà expiré', 'permis expiré refusé');
select th.expect_error($q$select th.up(1,'role','chauffeur_vtc','Permis de conduire', current_date + 9000)$q$, 'trop lointaine', 'année aberrante refusée');
select th.keep('permis', th.up(1,'role','chauffeur_vtc','Permis de conduire', current_date + 400));
select th.up(1,'role','chauffeur_vtc','Documents du véhicule');
select th.check_true((select bool_and(review = 'initial') from public.documents), 'premier dépôt : examiné avec le dossier');
select public.request_role('chauffeur_vtc','{}');
select th.up(1,'role','loueur','Carte grise'); select th.up(1,'role','loueur','Assurance', current_date + 400); select th.up(1,'role','loueur','Visite technique', current_date + 400);
select public.request_role('loueur','{}');
select th.exp(th.id('permis'), current_date - 1);
select th.as_user(th.u(9));
select th.expect_error(format($q$select public.decide_role(%L,'chauffeur_vtc','actif',null)$q$, th.u(1)), 'Permis de conduire', 'l''équipe ne valide pas un permis expiré');
select th.exp(th.id('permis'), current_date + 400);
select public.decide_role(th.u(1)::uuid,'chauffeur_vtc','actif',null); select public.decide_role(th.u(1)::uuid,'loueur','actif',null);

-- Véhicules
select th.as_user(th.u(1));
select th.keep('vtc', public.vtc_add_vehicle('EXP VTC','Yaris','eco',4));
select th.keep('loc', public.rental_add_vehicle('voiture','EXP LOC','Yaris','Korhogo','Centre','',false,10000,0,true,null));
select th.up(1,'vehicule',th.id('vtc')::text,'Carte grise'); select th.keep('avtc', th.up(1,'vehicule',th.id('vtc')::text,'Assurance', current_date + 20)); select th.up(1,'vehicule',th.id('vtc')::text,'Visite technique', current_date + 400);
select th.up(1,'vehicule',th.id('loc')::text,'Carte grise'); select th.keep('aloc', th.up(1,'vehicule',th.id('loc')::text,'Assurance', current_date + 400)); select th.up(1,'vehicule',th.id('loc')::text,'Visite technique', current_date + 400);
select th.as_user(th.u(9)); select public.vtc_approve_vehicle(th.id('vtc'), true); select public.rental_decide_vehicle(th.id('loc'), true);
select th.as_user(th.u(1));
select th.check_true((select count(*) = 1 and min(about) = 'EXP VTC' and not bool_or(refused) from public.doc_my_alerts()), 'rappel : assurance du VTC à renouveler sous 30 jours');
select public.vtc_set_online(true, th.id('vtc'), 'Plateau');

-- Expiration : nouvelles activités bloquées, sortie possible
select th.exp(th.id('avtc'), current_date - 1);
select public.vtc_set_online(false, null, null);
select th.expect_error(format($q$select public.vtc_set_online(true, %L, 'Plateau')$q$, th.id('vtc')), 'Assurance', 'assurance expirée : impossible de passer en ligne');
select th.exp(th.id('avtc'), current_date + 5); select public.vtc_set_online(true, th.id('vtc'), 'Plateau');
select th.as_user(th.u(2)); select th.keep('r', public.vtc_request('Plateau','Cocody','eco'));
select th.exp(th.id('avtc'), current_date - 1);
select th.as_user(th.u(1));
select th.expect_error(format($q$select public.vtc_accept(%L)$q$, th.id('r')), 'Assurance', 'expirée pendant qu''il est en ligne : course non acceptable');

-- Renouvellement : à vérifier, activité maintenue, puis refus et blocage
select th.keep('n1', th.up(1,'vehicule',th.id('vtc')::text,'Assurance', current_date + 365));
select th.check_true((select review = 'a_verifier' from public.documents where id = th.id('n1')), 'renouvellement : à vérifier par l''équipe');
select public.vtc_accept(th.id('r'));
select th.expect_error(format($q$select public.doc_decide(%L, true)$q$, th.id('n1')), 'équipe Transvia', 'on n''accepte pas son propre document');
select th.as_user(th.u(9));
select th.expect_error(format($q$select public.doc_decide(%L, false, '')$q$, th.id('n1')), 'Motif', 'refus sans motif interdit');
select public.doc_decide(th.id('n1'), false, 'Attestation illisible');
select th.expect_error(format($q$select public.doc_decide(%L, true)$q$, th.id('n1')), 'déjà traité', 'décision non rejouable');
select th.as_user(th.u(1));
select th.check_true((select refused and reason = 'Attestation illisible' from public.doc_my_alerts() limit 1), 'refus signalé avec son motif');
select th.check_true((select status = 'acceptee' from public.vtc_rides where id = th.id('r')), 'la course déjà acceptée va à son terme');
select th.keep('n2', th.up(1,'vehicule',th.id('vtc')::text,'Assurance', current_date + 365));
select th.as_user(th.u(9)); select public.doc_decide(th.id('n2'), true);
select th.as_user(th.u(1)); select th.check_true((select count(*) from public.doc_my_alerts()) = 0, 'document accepté : plus d''alerte');

-- Location
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.rental_search('Korhogo', current_date + 1, current_date + 1)) = 1, 'location visible, papiers à jour');
select th.exp(th.id('aloc'), current_date - 1);
select th.check_true((select count(*) from public.rental_search('Korhogo', current_date + 1, current_date + 1)) = 0, 'assurance expirée : véhicule retiré de la recherche');
select th.expect_error(format($q$select public.rental_request(%L, current_date + 1, current_date + 1, false, 'PC-12345', true, 10000)$q$, th.id('loc')), 'indisponible', 'et non réservable');
select th.check_true(th.bal(2) = 100000 - (select price_fcfa from public.vtc_rides where id = th.id('r')), 'réservation refusée : rien débité');
select th.check_true((select count(*) from public.doc_my_alerts()) = 0, 'chacun ne voit que ses alertes');
reset role; set role anon; select th.as_user(null);
select th.expect_error($q$select * from public.doc_my_alerts()$q$, 'permission denied', 'anonyme : pas d''alertes');
reset role;
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 10 PASSENT ==='; end $$;
