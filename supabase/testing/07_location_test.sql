-- Tests réels du Lot 7 (Location).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000071' || n::text $$;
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

-- 1 Loueur, 2 Locataire, 3 Locataire B (identité non vérifiée), 4 Loueur non validé, 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'l' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507300000' || n)
from (values (1,'Loueur A'),(2,'Locataire A'),(3,'Locataire B'),(4,'Loueur B'),(9,'Admin7')) v(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
create function th.shift(p_k text, p_days int) returns void language sql security definer as
  $$ update public.rental_bookings set start_date = start_date + p_days, end_date = end_date + p_days where id = th.id(p_k) $$;
create function th.age(p_k text, p_h int) returns void language sql security definer as
  $$ update public.rental_bookings set created_at = created_at - make_interval(hours => p_h), return_declared_at = return_declared_at - make_interval(hours => p_h) where id = th.id(p_k) $$;
create function th.code(p_k text) returns text language sql security definer as $$ select handover_code from public.rental_bookings where id = th.id(p_k) $$;
create function th.st(p_k text) returns text language sql security definer as $$ select status::text from public.rental_bookings where id = th.id(p_k) $$;
grant execute on all functions in schema th to anon, authenticated;

set role authenticated;
select th.as_user(th.u(9));
select public.wallet_adjust(th.u(2)::uuid, 2000000, 'dotation test');
select public.wallet_adjust(th.u(3)::uuid, 2000000, 'dotation test');

-- ===== Rôle, annonces, validation =====
select th.as_user(th.u(1));
select th.expect_error($q$select public.rental_add_vehicle('voiture','CI 1 LO','Yaris','Abidjan','Cocody','',false,20000,100000,true,10000)$q$, 'Rôle Loueur', 'sans rôle : annonce refusée');
select public.submit_identity('CNI', 'CI-LO-1');
select public.request_role('loueur', array['Carte grise','Assurance','Visite technique']);
select th.as_user(th.u(2)); select public.submit_identity('CNI', 'CI-LO-2');
select th.as_user(th.u(9));
select public.decide_identity(th.u(1)::uuid, 'verifie', null);
select public.decide_role(th.u(1)::uuid, 'loueur', 'actif', null);
select public.decide_identity(th.u(2)::uuid, 'verifie', null);
select th.as_user(th.u(1));
select th.keep('v1', public.rental_add_vehicle('voiture','ci 1  lo','Toyota Yaris','Abidjan','Cocody','Clim',false,20000,100000,true,10000));
select th.keep('v2', public.rental_add_vehicle('camion','CI 2 LO','Renault Midlum','Abidjan','Yopougon','',true,80000,500000,true,null));
select th.expect_error($q$select public.rental_add_vehicle('voiture','CI 1 LO','Autre','Abidjan','Cocody','',false,20000,0,true,null)$q$, 'déjà enregistrée', 'plaque unique (casse et espaces ignorés)');
select th.expect_error($q$select public.rental_add_vehicle('voiture','CI 3 LO','Autre','Paris','Centre','',false,20000,0,true,null)$q$, 'non desservie', 'ville inconnue refusée');
select th.expect_error($q$select public.rental_add_vehicle('voiture','CI 3 LO','Autre','Abidjan','Cocody','',false,20000,0,false,null)$q$, 'au moins un mode', 'aucun mode de location : refusé');
select th.expect_error(format($q$select public.rental_decide_vehicle(%L, true)$q$, th.id('v1')), 'équipe Transvia', 'le loueur ne valide pas sa propre annonce');
select th.expect_error($q$update public.rental_vehicles set status = 'publiee'$q$, 'permission denied', 'écriture directe sur les annonces interdite');
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.rental_search('Abidjan', current_date + 5, current_date + 7)) = 0, 'annonce non validée : invisible');
select th.as_user(th.u(9));
select th.expect_error(format($q$select public.rental_decide_vehicle(%L, false, ' ')$q$, th.id('v1')), 'Motif', 'refus sans motif interdit');
select public.rental_decide_vehicle(th.id('v1'), false, 'Assurance illisible');
select th.as_user(th.u(1));
select th.check_true(public.rental_add_vehicle('voiture','CI 1 LO','Toyota Yaris','Abidjan','Cocody','Clim',false,20000,100000,true,10000) = th.id('v1'), 'annonce refusée : corrigée et renvoyée');
select th.as_user(th.u(9));
select public.rental_decide_vehicle(th.id('v1'), true);
select public.rental_decide_vehicle(th.id('v2'), true);

-- ===== Recherche et réservation =====
select th.as_user(th.u(2));
select th.check_true((select days = 3 and rental_fcfa = 60000 and deposit_fcfa = 100000 from public.rental_search('Abidjan', current_date + 5, current_date + 7, 'voiture')), 'devis sans chauffeur : 3 jours + caution');
select th.check_true((select rental_fcfa = 90000 and deposit_fcfa = 0 from public.rental_search('Abidjan', current_date + 5, current_date + 7, null, true)), 'devis avec chauffeur : supplément, sans caution, camion exclu');
select th.expect_error($q$select * from public.rental_search('Abidjan', current_date + 5, current_date + 4)$q$, 'Dates invalides', 'dates inversées');
select th.expect_error(format($q$select public.rental_request(%L, current_date + 5, current_date + 7, false, '', true, 160000)$q$, th.id('v1')), 'permis', 'sans permis : refusé');
select th.expect_error(format($q$select public.rental_request(%L, current_date + 5, current_date + 7, false, 'PC-12345', false, 740000)$q$, th.id('v2')), 'permis C', 'camion : certification permis C exigée');
select th.expect_error(format($q$select public.rental_request(%L, current_date + 5, current_date + 7, true, null, false, 240000)$q$, th.id('v2')), 'sans chauffeur uniquement', 'mode non proposé refusé');
select th.expect_error(format($q$select public.rental_request(%L, current_date + 5, current_date + 7, false, 'PC-12345', true, 1000)$q$, th.id('v1')), 'tarif a changé', 'montant affiché différent : rien débité');
select th.expect_error(format($q$select public.rental_request(%L, current_date + 5, current_date + 34, false, 'PC-12345', true, 2900000)$q$, th.id('v2')), 'insuffisant', 'solde insuffisant (caution comprise)');
select th.keep('b1', public.rental_request(th.id('v1'), current_date + 5, current_date + 7, false, 'PC-12345', true, 160000));
select th.check_true(th.bal(2) = 1840000, 'Wallet débité : location + caution');
select th.check_true(public.rental_my_code(th.id('b1')) is null, 'code de remise caché avant acceptation');
select th.check_true((select count(*) from public.rental_contact(th.id('b1'))) = 0, 'coordonnées cachées avant acceptation');
select th.check_true((select count(*) from public.rental_search('Abidjan', current_date + 7, current_date + 8, 'voiture')) = 0, 'dates occupées : véhicule retiré de la recherche');
select th.expect_error(format($q$select public.rental_request(%L, current_date + 7, current_date + 8, false, 'PC-12345', true, 140000)$q$, th.id('v1')), 'déjà réservé', 'double réservation impossible');
select th.check_true((select count(*) from public.rental_search('Abidjan', current_date + 8, current_date + 9, 'voiture')) = 1, 'lendemain de la fin : disponible');
select th.as_user(th.u(3));
select th.expect_error(format($q$select public.rental_request(%L, current_date + 20, current_date + 21, false, 'PC-12345', true, 140000)$q$, th.id('v1')), 'Identité', 'identité non vérifiée : refusé');
select th.check_true((select count(*) from public.rental_bookings) = 0, 'un tiers ne voit aucune location');
select th.expect_error(format($q$select public.rental_cancel(%L)$q$, th.id('b1')), 'introuvable', 'un tiers n''annule pas');
select th.as_user(th.u(1));
select th.expect_error(format($q$select public.rental_request(%L, current_date + 20, current_date + 21, false, 'PC-12345', true, 140000)$q$, th.id('v1')), 'propre véhicule', 'on ne loue pas son propre véhicule');
select th.expect_error($q$select handover_code from public.rental_bookings$q$, 'permission denied', 'le loueur ne lit pas le code de remise');
select th.as_user(th.u(2));
select th.expect_error(format($q$select public.rental_accept(%L)$q$, th.id('b1')), 'Rôle Loueur', 'le locataire n''accepte pas à la place du loueur');

-- ===== Cycle normal =====
select th.as_user(th.u(1));
select public.rental_accept(th.id('b1'));
select th.check_true((select phone from public.rental_contact(th.id('b1'))) = '+225073000002', 'coordonnées du locataire après acceptation');
select th.expect_error(format($q$select public.rental_handover(%L, %L, 1000, '')$q$, th.id('b1'), th.code('b1')), 'à partir du', 'remise avant la date refusée');
select th.shift('b1', -5);
select th.expect_error(format($q$select public.rental_handover(%L, 'x', 1000, '')$q$, th.id('b1')), 'incorrect', 'mauvais code de remise');
select public.rental_handover(th.id('b1'), th.code('b1'), 1000, 'RAS');
select th.expect_error(format($q$select public.rental_cancel(%L)$q$, th.id('b1')), 'déjà commencée', 'annulation impossible une fois le véhicule remis');
select th.expect_error(format($q$select public.rental_confirm_return(%L, 900, '')$q$, th.id('b1')), 'inférieur', 'kilométrage incohérent refusé');
select th.check_true(public.rental_confirm_return(th.id('b1'), 1350, 'OK') = 54000, 'retour : loueur payé 60 000 − 10 %');
select th.check_true(th.bal(1) = 54000 and th.bal(2) = 1940000, 'caution rendue au locataire');
select th.expect_error(format($q$select public.rental_confirm_return(%L, 1400, '')$q$, th.id('b1')), 'pas en cours', 'retour non rejouable');
select public.rental_rate(th.id('b1'), 5);
select th.expect_error(format($q$select public.rental_rate(%L, 1)$q$, th.id('b1')), 'déjà notée', 'une seule note par partie');
select th.as_user(th.u(2));
select public.rental_rate(th.id('b1'), 4);
select th.check_true((select stars = 4 and ratings = 1 from public.rental_search('Abidjan', current_date + 5, current_date + 7, 'voiture')), 'note affichée dans la recherche');

-- ===== Annulations =====
select th.keep('b2', public.rental_request(th.id('v1'), current_date + 5, current_date + 5, false, 'PC-12345', true, 120000));
select th.as_user(th.u(1)); select public.rental_accept(th.id('b2'));
select th.as_user(th.u(2));
select th.check_true(public.rental_cancel(th.id('b2')) = 120000 and th.bal(2) = 1940000, 'annulation à plus de 24 h : tout est rendu');
select th.keep('b3', public.rental_request(th.id('v1'), current_date, current_date, false, 'PC-12345', true, 120000));
select th.as_user(th.u(1)); select public.rental_accept(th.id('b3'));
select th.as_user(th.u(2));
select th.check_true(public.rental_cancel(th.id('b3')) = 110000 and th.bal(1) = 63000, 'annulation tardive : 50 % gardés, caution rendue, loueur net 9 000');
select th.keep('b4', public.rental_request(th.id('v1'), current_date, current_date, false, 'PC-12345', true, 120000));
select th.as_user(th.u(1));
select th.check_true(public.rental_cancel(th.id('b4')) = 120000 and th.st('b4') = 'refusee', 'refus du loueur : remboursement intégral');

-- ===== Litige =====
select th.as_user(th.u(2));
select th.keep('b5', public.rental_request(th.id('v1'), current_date, current_date + 1, false, 'PC-12345', true, 140000));
select th.as_user(th.u(1));
select public.rental_accept(th.id('b5'));
select public.rental_handover(th.id('b5'), th.code('b5'), 1350, '');
select public.rental_dispute(th.id('b5'), 'Pare-chocs cassé');
select th.expect_error(format($q$select public.rental_confirm_return(%L, 1400, '')$q$, th.id('b5')), 'pas en cours', 'litige : fonds gelés');
select th.expect_error(format($q$select public.rental_decide_dispute(%L, 0, 100000, 'moi')$q$, th.id('b5')), 'équipe Transvia', 'le loueur ne tranche pas');
select th.as_user(th.u(9));
select th.expect_error(format($q$select public.rental_decide_dispute(%L, 0, 100001, 'trop')$q$, th.id('b5')), 'Part de caution', 'pas plus que la caution');
select public.rental_decide_dispute(th.id('b5'), 0, 30000, 'Devis de réparation');
select th.check_true(th.bal(1) = 63000 + 36000 + 30000 and th.bal(2) = 1930000 - 40000 - 30000, 'litige tranché : loueur dédommagé, solde de caution rendu');

-- ===== Échéances =====
select th.as_user(th.u(2));
select th.keep('b6', public.rental_request(th.id('v1'), current_date + 10, current_date + 10, false, 'PC-12345', true, 120000));
select th.age('b6', 25);
select th.as_user(th.u(1));
select th.expect_error(format($q$select public.rental_accept(%L)$q$, th.id('b6')), 'expirée', 'demande de plus de 24 h : plus acceptable');
select public.rental_sweep();
select th.check_true(th.st('b6') = 'expiree' and th.bal(2) = 1860000, 'sans réponse sous 24 h : remboursé');
select th.as_user(th.u(2));
select th.keep('b7', public.rental_request(th.id('v1'), current_date, current_date, false, 'PC-12345', true, 120000));
select th.as_user(th.u(1)); select public.rental_accept(th.id('b7'));
select public.rental_handover(th.id('b7'), th.code('b7'), 1400, '');
select th.as_user(th.u(2)); select public.rental_declare_return(th.id('b7'));
select public.rental_sweep();
select th.check_true(th.st('b7') = 'en_cours', 'retour déclaré : le loueur a 48 h pour contester');
select th.age('b7', 49); select public.rental_sweep();
select th.check_true(th.st('b7') = 'terminee' and th.bal(2) = 1840000, 'loueur silencieux 48 h : location close, caution rendue');
select th.keep('b8', public.rental_request(th.id('v1'), current_date, current_date, true, null, false, 30000));
select th.as_user(th.u(1)); select public.rental_accept(th.id('b8'));
select th.shift('b8', -2); select public.rental_sweep();
select th.check_true(th.st('b8') = 'litige', 'véhicule jamais remis : litige automatique');

-- ===== Rôle suspendu, disponibilité, droits =====
select public.rental_update_vehicle(th.id('v2'), 90000, 500000, false);
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.rental_search('Abidjan', current_date + 40, current_date + 41, 'camion')) = 0, 'véhicule mis indisponible : masqué');
select th.expect_error(format($q$select public.rental_update_vehicle(%L, 5000, 0, true)$q$, th.id('v1')), 'introuvable', 'on ne modifie pas l''annonce d''un autre');
select th.expect_error(format($q$select public.rental_settle(%L, 0, 0, 'terminee')$q$, th.id('b8')), 'permission denied', 'clôture interne non appelable');
select th.expect_error($q$update public.rental_bookings set deposit_fcfa = 0$q$, 'permission denied', 'écriture directe sur les locations interdite');
select th.as_user(th.u(9));
select public.decide_role(th.u(1)::uuid, 'loueur', 'suspendu', 'test');
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.rental_search('Abidjan', current_date + 40, current_date + 41)) = 0, 'loueur suspendu : ses annonces disparaissent');
reset role; set role anon; select th.as_user(null);
select th.expect_error($q$select * from public.rental_vehicles$q$, 'permission denied', 'anonyme : annonces illisibles');
select th.expect_error($q$select * from public.rental_search('Abidjan', current_date, current_date)$q$, 'permission denied', 'anonyme : recherche refusée');
select th.check_true((select count(*) from public.colis_track('TVC-INCONNU')) = 0, 'correctif : suivi public des colis de nouveau accessible sans compte');
reset role;
select th.check_true(
  not exists (select 1 from public.wallets w where w.balance_fcfa <> (select coalesce(sum(e.amount_fcfa), 0) from public.wallet_entries e where e.profile_id = w.profile_id)),
  'cohérence globale : chaque solde = somme de son journal');
select th.check_true((select bool_and(rental_fcfa = rental_refund_fcfa + owner_net_fcfa + commission_fcfa) from public.rental_bookings where status in ('terminee','annulee','refusee','expiree')),
  'chaque location close : payé = remboursé + loueur + commission');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 7 PASSENT ==='; end $$;
