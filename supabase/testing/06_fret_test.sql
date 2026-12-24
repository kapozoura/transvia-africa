-- Tests réels du Lot 6 (Fret). 
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-0000000000b' || n::text $$;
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



-- Comptes : 1 Chauffeur A, 2 Chauffeur B, 3 Client A, 4 Client B (sans fonds), 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'f' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507200000' || n)
from (values (1,'Chauffeur Fret A'),(2,'Chauffeur Fret B'),(3,'Client A'),(4,'Client B'),(9,'Admin6')) v(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;

set role authenticated;
select th.as_user(th.u(9));
select public.wallet_adjust(th.u(3)::uuid, 1000000, 'dotation test');

-- ===== Rôles et camions =====
select th.as_user(th.u(1));
select th.expect_error($q$select public.fret_add_truck('CI 7001 FR', 'Mercedes Actros', 'semi', 90, 30000)$q$, 'Rôle Chauffeur Fret', 'sans rôle : ajout de camion refusé');
select public.submit_identity('CNI', 'CI-FR-1');
select public.request_role('chauffeur_fret', array['Permis C','Carte grise du camion','Assurance marchandises']);
select th.as_user(th.u(2));
select public.submit_identity('CNI', 'CI-FR-2');
select public.request_role('chauffeur_fret', array['Permis C','Carte grise du camion','Assurance marchandises']);
select th.as_user(th.u(9));
select public.decide_identity(th.u(1)::uuid, 'verifie', null);
select public.decide_role(th.u(1)::uuid, 'chauffeur_fret', 'actif', null);
select public.decide_identity(th.u(2)::uuid, 'verifie', null);
select public.decide_role(th.u(2)::uuid, 'chauffeur_fret', 'actif', null);
select th.as_user(th.u(1));
select th.keep('t1', public.fret_add_truck('ci 7001 fr', 'Mercedes Actros', 'semi', 90, 30000));
select th.expect_error($q$select public.fret_add_truck('CI 7001 FR', 'Autre', 'semi', 10, 5000)$q$, 'déjà enregistrée', 'plaque unique');
select th.as_user(th.u(2));
select th.keep('t2', public.fret_add_truck('CI 7002 FR', 'Citerne Volvo', 'citerne', 30, 25000));
select th.as_user(th.u(3));
select th.expect_error(format($q$select public.fret_approve_truck(%L, true)$q$, th.id('t1')), 'équipe Transvia', 'un client n''approuve pas un camion');
select th.as_user(th.u(9));
select public.fret_approve_truck(th.id('t1'), true);
select public.fret_approve_truck(th.id('t2'), true);

-- ===== Devis et création =====
select th.as_user(th.u(3));
select th.expect_error($q$select * from public.fret_quote('Abidjan', 'Bouaké', 100, 'semi')$q$, '500 kg', 'moins de 500 kg : renvoyé vers Colis');
select th.expect_error($q$select * from public.fret_quote('Abidjan', 'Paris', 5000, 'semi')$q$, 'Liaison', 'liaison hors réseau refusée');
select th.check_true((select price_fcfa from public.fret_quote('Abidjan', 'Bouaké', 10000, 'semi')) > (select price_fcfa from public.fret_quote('Abidjan', 'Bouaké', 10000, 'plateau')), 'devis : semi-remorque plus cher que plateau');
select th.expect_error($q$select public.fret_create('Abidjan','Bouaké','Zone 4','Marché','2020-01-01','generales','semi','Riz',10000,40,'Awa','0701020304')$q$, 'passée', 'date d''enlèvement passée refusée');
select th.expect_error($q$select public.fret_create('Abidjan','Bouaké','Zone 4','Marché',current_date + 2,'generales','semi','Riz',10000,40,'Awa','123')$q$, 'Téléphone', 'téléphone destinataire invalide');
select th.as_user(th.u(4));
select th.expect_error($q$select public.fret_create('Abidjan','Bouaké','Zone 4','Marché',current_date + 2,'generales','semi','Riz',10000,40,'Awa','0701020304')$q$, 'Solde Wallet insuffisant', 'sans fonds : demande refusée');
select th.as_user(th.u(3));
select th.keep('m1', public.fret_create('Abidjan','Bouaké','Zone industrielle de Yopougon','Marché de gros de Bouaké',current_date + 2,'generales','semi','Sacs de riz',10000,40,'Awa Traoré','07 01 02 03 04'));
select th.check_true(th.bal(3) = 1000000 - (select price_fcfa from public.fret_missions where id = th.id('m1')), 'Wallet débité du prix du fret');
select th.check_true((select ref like 'TVF-%' from public.fret_missions where id = th.id('m1')) and length(public.fret_my_otp(th.id('m1'))) = 6, 'référence TVF et code de livraison à 6 chiffres');
select th.keep('m2', public.fret_create('Abidjan','Bouaké','Zone 4','Marché',current_date + 2,'btp','semi','Ciment',15000,40,'Koffi','0505050505'));
select th.keep('m3', public.fret_create('Abidjan','Yamoussoukro','Port','Dépôt',current_date + 2,'btp','semi','Fer',5000,10,'Yao','0606060606'));
select th.keep('m4', public.fret_create('Abidjan','Bouaké','Zone 4','Marché',current_date + 3,'generales','citerne','Huile',8000,20,'Nina','0707070707'));

-- ===== Confidentialité du code =====
select th.as_user(th.u(1));
select th.expect_error(format($q$select otp from public.fret_missions where id = %L$q$, th.id('m1')), 'permission denied', 'le chauffeur ne peut pas lire le code de livraison');
select th.check_true(public.fret_my_otp(th.id('m1')) is null, 'seul le client obtient le code');
select th.check_true((select count(*) from public.fret_missions) = 0, 'le chauffeur ne voit que ses missions');
select th.check_true((select count(*) from public.fret_open_missions()) = 3, 'chauffeur semi : voit les 3 missions semi (pas la citerne)');
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.fret_open_missions()) = 1, 'chauffeur citerne : voit seulement la mission citerne');
select th.expect_error(format($q$select public.fret_accept(%L, %L)$q$, th.id('m1'), th.id('t2')), 'incompatible', 'camion de mauvais type refusé');
select th.as_user(th.u(4));
select th.check_true((select count(*) from public.fret_missions) = 0, 'un autre client ne voit pas les missions');

-- ===== Capacité : volume, charge utile, trajet =====
select th.as_user(th.u(1));
select public.fret_accept(th.id('m1'), th.id('t1'));
select th.expect_error(format($q$select public.fret_accept(%L, %L)$q$, th.id('m3'), th.id('t1')), 'autre trajet', 'camion engagé sur un autre trajet : refusé');
select public.fret_accept(th.id('m2'), th.id('t1'));
select th.as_user(th.u(3));
select th.keep('m5', public.fret_create('Abidjan','Bouaké','Zone 4','Marché',current_date + 2,'generales','semi','Lourd',6000,5,'Lourd','0801010101'));
select th.keep('m6', public.fret_create('Abidjan','Bouaké','Zone 4','Marché',current_date + 2,'generales','semi','Volumineux',2000,20,'Volu','0802020202'));
select th.as_user(th.u(1));
select th.expect_error(format($q$select public.fret_accept(%L, %L)$q$, th.id('m5'), th.id('t1')), 'Charge utile', 'charge utile dépassée : refusé');
select th.expect_error(format($q$select public.fret_accept(%L, %L)$q$, th.id('m6'), th.id('t1')), 'Volume insuffisant', 'volume dépassé : refusé');
select th.as_user(th.u(2));
select th.expect_error(format($q$select public.fret_accept(%L, %L)$q$, th.id('m6'), th.id('t2')), 'incompatible', 'mission semi sur citerne refusée');
select th.as_user(th.u(1));
select th.expect_error(format($q$select public.fret_accept(%L, %L)$q$, th.id('m1'), th.id('t1')), 'déjà prise', 'mission déjà acceptée');

-- ===== Désistement du chauffeur : retour au pool =====
select public.fret_driver_cancel(th.id('m2'));
select th.as_user(th.u(3));
select th.check_true((select status = 'disponible' and driver_id is null from public.fret_missions where id = th.id('m2')), 'désistement : mission de nouveau disponible');
select th.check_true(public.fret_cancel(th.id('m2')) = (select price_fcfa from public.fret_missions where id = th.id('m2')), 'annulation client avant acceptation : remboursement intégral');
select th.expect_error(format($q$select public.fret_cancel(%L)$q$, th.id('m2')), 'déjà en route', 'annulation non rejouable');
-- annulation après acceptation : 10 % de frais, versés au chauffeur net de commission
select th.check_true(public.fret_cancel(th.id('m1')) = (select price_fcfa - round(price_fcfa * 0.10) from public.fret_missions where id = th.id('m1')), 'annulation après acceptation : frais de 10 %');
select th.as_user(th.u(1));
select th.check_true(th.bal(1) = (select driver_net_fcfa from public.fret_missions where id = th.id('m1')) and th.bal(1) > 0, 'frais d''annulation versés au chauffeur net de 8 %');

-- ===== Enlèvement (pesée), livraison (code), paiement =====
select th.as_user(th.u(3));
select th.keep('m7', public.fret_create('Abidjan','Bouaké','Zone 4','Marché',current_date + 1,'denrees','semi','Cacao',12000,45,'Moussa Koné','0709090909'));
select set_config('th.otp7', public.fret_my_otp(th.id('m7')), false);
select th.as_user(th.u(1));
select public.fret_accept(th.id('m7'), th.id('t1'));
select th.expect_error(format($q$select public.fret_deliver(%L, '000000')$q$, th.id('m7')), 'pas en cours', 'livraison avant enlèvement refusée');
select th.expect_error(format($q$select public.fret_start(%L, 15000)$q$, th.id('m7')), '15 %', 'poids constaté +15 % : enlèvement refusé');
select th.expect_error(format($q$select public.fret_start(%L, 31000)$q$, th.id('m7')), 'Surcharge', 'surcharge du camion refusée');
select public.fret_start(th.id('m7'), 12300);
select th.check_true((select status = 'en_cours' and measured_weight_kg = 12300 from public.fret_missions where id = th.id('m7')), 'enlèvement : poids constaté enregistré');
select th.as_user(th.u(3));
select th.expect_error(format($q$select public.fret_cancel(%L)$q$, th.id('m7')), 'déjà en route', 'client : annulation impossible une fois en route');
select th.as_user(th.u(1));
select th.expect_error(format($q$select public.fret_deliver(%L, '999999')$q$, th.id('m7')), 'incorrect', 'mauvais code de livraison refusé');
select th.check_true(public.fret_deliver(th.id('m7'), current_setting('th.otp7')) = (select price_fcfa - round(price_fcfa * 0.08) from public.fret_missions where id = th.id('m7')), 'livraison : net chauffeur = prix − 8 %');
select th.expect_error(format($q$select public.fret_deliver(%L, %L)$q$, th.id('m7'), current_setting('th.otp7')), 'pas en cours', 'livraison non rejouable');

-- ===== Expiration =====
select th.as_user(th.u(3));
select th.keep('m8', public.fret_create('Abidjan','Bouaké','Zone 4','Marché',current_date,'generales','plateau','Divers',1000,5,'Ibrahim','0710101010'));
reset role;
update public.fret_missions set pickup_date = current_date - 1 where id = th.id('m8');
set role authenticated;
select th.as_user(th.u(3));
select th.check_true(public.fret_sweep() >= 1, 'balayage : au moins une demande expirée');
select th.check_true((select status = 'annulee' and refunded_fcfa = price_fcfa from public.fret_missions where id = th.id('m8')), 'date passée sans chauffeur : annulé et remboursé');

-- ===== Suivi public, sécurité, cohérence =====
select set_config('th.ref7', (select ref from public.fret_missions where id = th.id('m7')), false);
reset role;
set role anon;
select th.as_user(null);
select th.check_true((select count(*) from public.fret_track(current_setting('th.ref7'))) >= 4, 'suivi public sans compte : chronologie complète');
select th.expect_error($q$select * from public.fret_missions$q$, 'permission denied', 'anonyme : table des missions illisible');
reset role;
set role authenticated;
select th.as_user(th.u(3));
select th.expect_error($q$update public.fret_missions set price_fcfa = 1$q$, 'permission denied', 'écriture directe sur les missions interdite');
select th.as_user(th.u(1));
select th.expect_error(format($q$select public.fret_approve_truck(%L, false)$q$, th.id('t1')), 'équipe Transvia', 'un chauffeur n''(dés)approuve pas son camion');
reset role;
select th.check_true(
  not exists (select 1 from public.wallets w where w.balance_fcfa <> (select coalesce(sum(e.amount_fcfa), 0) from public.wallet_entries e where e.profile_id = w.profile_id)),
  'cohérence globale : chaque solde = somme de son journal');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 6 PASSENT ==='; end $$;
