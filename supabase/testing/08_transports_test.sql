-- Tests réels du Lot 8 (Transports publics).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000081' || n::text $$;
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

-- 1 Opérateur, 2 Voyageur, 3 Contrôleur, 4 Opérateur B, 5 Voyageur sans fonds, 9 admin
insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 't' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+22507400000' || n)
from (values (1,'Opérateur A'),(2,'Voyageur A'),(3,'Contrôleur A'),(4,'Opérateur B'),(5,'Voyageur B'),(9,'Admin8')) v(n, nm);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
create function th.pcode(p_k text) returns text language sql security definer as $$ select code from public.tp_passes where id = th.id(p_k) $$;
create function th.pshift(p_k text, d int) returns void language sql security definer as $$ update public.tp_passes set valid_from = valid_from + d, valid_until = valid_until + d where id = th.id(p_k) $$;
create function th.pst(p_k text) returns text language sql security definer as $$ select status::text from public.tp_passes where id = th.id(p_k) $$;
create function th.line(p_code text, p_stops text, p_fare int default 200) returns uuid language sql as
  $$ select public.tp_submit_line(p_code, 'bus', '00:00', '23:50', 10, true, p_fare, p_stops::jsonb) $$;
grant execute on all functions in schema th to anon, authenticated;

set role authenticated;
select th.as_user(th.u(9));
select public.wallet_adjust(th.u(2)::uuid, 100000, 'dotation test');

-- ===== Rôle et réseau =====
select th.as_user(th.u(1));
select th.expect_error($q$select public.tp_save_operator('Réseau A', null, null, null)$q$, 'Rôle Opérateur', 'sans rôle : refusé');
select public.submit_identity('CNI', 'CI-TP-1');
select public.request_role('operateur_tp', array['Autorisation de l''autorité','Assurance passagers']);
select th.as_user(th.u(4)); select public.submit_identity('CNI', 'CI-TP-4');
select public.request_role('operateur_tp', array['Autorisation de l''autorité','Assurance passagers']);
select th.as_user(th.u(9));
select public.decide_identity(th.u(1)::uuid, 'verifie', null); select public.decide_role(th.u(1)::uuid, 'operateur_tp', 'actif', null);
select public.decide_identity(th.u(4)::uuid, 'verifie', null); select public.decide_role(th.u(4)::uuid, 'operateur_tp', 'actif', null);
select th.as_user(th.u(1));
select th.expect_error($q$select th.line('1', '[{"name":"Gare","zone":"Plateau","min":0},{"name":"Fin","zone":"Cocody","min":20}]')$q$, 'nom de votre réseau', 'réseau à nommer d''abord');
select th.expect_error($q$select public.tp_save_operator('Réseau A', 50, null, null)$q$, '100 à 200', 'prix de pass hors bornes');
select public.tp_save_operator('Réseau A', 700, 3000, null);

-- ===== Lignes et validation =====
select th.expect_error($q$select th.line('1', '[{"name":"Gare","zone":"Plateau","min":0}]')$q$, '2 à 40 arrêts', 'un seul arrêt refusé');
select th.expect_error($q$select th.line('1', '[{"name":"Gare","zone":"Plateau","min":0},{"name":"Fin","zone":"Paris","min":20}]')$q$, 'quartier inconnu', 'quartier hors réseau');
select th.expect_error($q$select th.line('1', '[{"name":"Gare","zone":"Plateau","min":0},{"name":"Fin","zone":"Cocody","min":0}]')$q$, 'augmentent', 'minutes non croissantes');
select th.expect_error($q$select public.tp_submit_line('1','bus','20:00','06:00',10,true,200,'[]')$q$, 'Horaires invalides', 'dernier départ avant le premier');
select th.keep('l1', th.line('1', '[{"name":"Gare Sud","zone":"Plateau","min":0},{"name":"Adjamé Gare","zone":"Adjamé","min":15},{"name":"Abobo Mairie","zone":"Abobo","min":40}]'));
select th.keep('l2', th.line('2', '[{"name":"Adjamé Liberté","zone":"Adjamé","min":0},{"name":"Yop Siporex","zone":"Yopougon","min":25}]', 300));
select th.expect_error($q$select th.line('1', '[{"name":"Gare","zone":"Plateau","min":0},{"name":"Fin","zone":"Cocody","min":20}]')$q$, 'déjà une ligne', 'numéro unique par opérateur');
select th.expect_error(format($q$select public.tp_decide_line(%L, true, true)$q$, th.id('l1')), 'équipe Transvia', 'l''opérateur ne se valide pas');
reset role; set role anon; select th.as_user(null);
select th.check_true((select count(*) from public.tp_passages('Plateau')) = 0 and (select count(*) from public.tp_lines) = 0 and (select count(*) from public.tp_stops) = 0, 'ligne non validée : invisible');
reset role; set role authenticated; select th.as_user(th.u(9));
select th.expect_error(format($q$select public.tp_decide_line(%L, false, false, '')$q$, th.id('l2')), 'Motif', 'refus sans motif interdit');
select public.tp_decide_line(th.id('l2'), false, false, 'Arrêt mal placé');
select th.as_user(th.u(1));
select th.check_true(th.line('2', '[{"name":"Adjamé Liberté","zone":"Adjamé","min":0},{"name":"Yop Siporex","zone":"Yopougon","min":25}]', 300) = th.id('l2'), 'ligne refusée : corrigée et renvoyée');
select th.as_user(th.u(9));
select public.tp_decide_line(th.id('l1'), true, true);
select public.tp_decide_line(th.id('l2'), true, false);

-- ===== Information publique, sans compte =====
reset role; set role anon; select th.as_user(null);
select th.check_true((select count(*) from public.tp_passages('Plateau')) = 1 and (select toward from public.tp_passages('Plateau')) = 'Abobo Mairie', 'terminus : un seul sens affiché');
select th.check_true((select count(*) from public.tp_passages('Adjamé')) = 3, 'arrêt intermédiaire : deux sens + terminus de l''autre ligne');
select th.check_true((select bool_and(array_length(next_at, 1) = 3 and next_at[1] >= date_trunc('minute', now()) and next_at[1] < now() + interval '25 minutes'
  and next_at[2] - next_at[1] in (interval '10 minutes', interval '20 minutes')) from public.tp_passages('Adjamé')), 'trois prochains passages, à la bonne fréquence');
select th.check_true((select official from public.tp_passages('Plateau')) and not (select bool_or(official) from public.tp_passages('Yopougon')), 'étiquette officielle / communautaire');
select th.check_true((select minutes = 45 and fare_fcfa = 200 and code2 is null from public.tp_plan('Plateau', 'Abobo')), 'itinéraire direct : 40 min + 5 d''attente');
select th.check_true((select minutes = 55 and fare_fcfa = 500 and transfer_zone = 'Adjamé' and toward2 = 'Yop Siporex' from public.tp_plan('Plateau', 'Yopougon')), 'itinéraire avec correspondance');
select th.check_true((select toward1 = 'Adjamé Liberté' and toward2 = 'Gare Sud' from public.tp_plan('Yopougon', 'Plateau')), 'sens retour correct');
select th.check_true((select count(*) from public.tp_plan('Plateau', 'Bingerville')) = 0, 'aucune liaison : vide');
select th.expect_error($q$select * from public.tp_passes$q$, 'permission denied', 'anonyme : titres illisibles');
select th.expect_error(format($q$select public.tp_buy('ticket', %L, null, 200)$q$, th.id('l1')), 'permission denied', 'anonyme : achat impossible');

-- ===== Alertes et favoris =====
reset role; set role authenticated; select th.as_user(th.u(4));
select th.expect_error(format($q$select public.tp_publish_alert(%L, true, 'Fausse alerte')$q$, th.id('l1')), 'introuvable', 'alerte sur la ligne d''un autre refusée');
select th.as_user(th.u(1));
select th.keep('a1', public.tp_publish_alert(th.id('l1'), true, 'Travaux à Adjamé'));
reset role; set role anon; select th.as_user(null);
select th.check_true((select count(*) from public.tp_alerts) = 1, 'alerte visible sans compte');
reset role; set role authenticated; select th.as_user(th.u(1)); select public.tp_lift_alert(th.id('a1'));
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.tp_alerts) = 0, 'alerte levée : disparue');
select public.tp_toggle_favorite(th.id('l1'));
select th.check_true((select count(*) from public.tp_favorites) = 1, 'favori ajouté');
select public.tp_toggle_favorite(th.id('l1'));
select th.check_true((select count(*) from public.tp_favorites) = 0, 'favori retiré');

-- ===== Titres =====
select th.expect_error(format($q$select public.tp_buy('ticket', %L, null, 100)$q$, th.id('l1')), 'tarif a changé', 'prix affiché différent : rien débité');
select th.expect_error(format($q$select public.tp_buy('mois', %L, null, 10000)$q$, th.u(1)), 'pas proposé', 'pass non proposé');
select th.expect_error(format($q$select public.tp_buy('jour', %L, current_date - 1, 700)$q$, th.u(1)), 'Premier jour', 'pass antidaté refusé');
select th.expect_error(format($q$select public.tp_buy('jour', %L, null, 700)$q$, th.u(4)), 'Aucune ligne', 'opérateur sans ligne : pas de pass');
select th.keep('p1', public.tp_buy('ticket', th.id('l1'), null, 200));
select th.keep('p2', public.tp_buy('semaine', th.u(1)::uuid, current_date, 3000));
select th.keep('p3', public.tp_buy('jour', th.u(1)::uuid, current_date + 5, 700));
select th.keep('p4', public.tp_buy('ticket', th.id('l1'), null, 200));
select th.check_true(th.bal(2) = 95900 and th.bal(1) = 0, 'Wallet débité, argent en séquestre');
select th.check_true((select count(*) from public.tp_my_codes()) = 4 and (select bool_and(code ~ '^[0-9]{8}$') from public.tp_my_codes()), 'codes à 8 chiffres pour le titulaire');
select th.as_user(th.u(5));
select th.expect_error(format($q$select public.tp_buy('ticket', %L, null, 200)$q$, th.id('l1')), 'insuffisant', 'solde insuffisant');
select th.expect_error(format($q$select public.tp_refund(%L)$q$, th.id('p1')), 'introuvable', 'un tiers ne se fait pas rembourser');
select th.check_true((select count(*) from public.tp_passes) = 0, 'un tiers ne voit pas les titres');

-- ===== Contrôle =====
select th.as_user(th.u(3));
select th.expect_error(format($q$select * from public.tp_validate(%L, %L)$q$, th.pcode('p1'), th.id('l1')), 'ne contrôlez pas', 'non-contrôleur refusé');
select th.as_user(th.u(1));
select th.expect_error($q$select code from public.tp_passes$q$, 'permission denied', 'l''opérateur ne lit pas les codes');
select th.expect_error($q$select public.tp_add_controller('inconnu@test.ci')$q$, 'Aucun compte', 'contrôleur sans compte');
select public.tp_add_controller('T3@test.ci');
select th.as_user(th.u(3));
select th.check_true((select count(*) from public.tp_control_lines()) = 2, 'le contrôleur voit les lignes de son réseau');
select th.expect_error(format($q$select * from public.tp_validate('00000000x', %L)$q$, th.id('l1')), 'inconnu', 'faux code refusé');
select th.expect_error(format($q$select * from public.tp_validate(%L, %L)$q$, th.pcode('p1'), th.id('l2')), 'autre ligne', 'ticket sur une autre ligne refusé');
select th.check_true((select kind = 'ticket' and holder = 'Voyageur A' from public.tp_validate(substr(th.pcode('p1'),1,4) || ' ' || substr(th.pcode('p1'),5), th.id('l1'))), 'ticket validé (espaces acceptés)');
select th.check_true(th.bal(1) = 190, 'opérateur payé 200 − 5 %');
select th.expect_error(format($q$select * from public.tp_validate(%L, %L)$q$, th.pcode('p1'), th.id('l1')), 'déjà utilisé', 'ticket non réutilisable');
select th.check_true((select previous_check is null from public.tp_validate(th.pcode('p2'), th.id('l2'))), 'pass semaine : valable sur toutes les lignes');
select th.check_true((select previous_check is not null from public.tp_validate(th.pcode('p2'), th.id('l1'))) and th.bal(1) = 3040, 'pass recontrôlé : contrôle précédent signalé, un seul versement');
select th.expect_error(format($q$select * from public.tp_validate(%L, %L)$q$, th.pcode('p3'), th.id('l1')), 'à partir du', 'pass pas encore commencé');
select th.as_user(th.u(1)); select public.tp_remove_controller(th.u(3)::uuid);
select th.as_user(th.u(3));
select th.expect_error(format($q$select * from public.tp_validate(%L, %L)$q$, th.pcode('p2'), th.id('l1')), 'ne contrôlez pas', 'contrôleur retiré : plus d''accès');

-- ===== Remboursement et échéances =====
select th.as_user(th.u(2));
select th.expect_error(format($q$select public.tp_refund(%L)$q$, th.id('p2')), 'a commencé', 'pass entamé non remboursable');
select th.expect_error(format($q$select public.tp_refund(%L)$q$, th.id('p1')), 'déjà utilisé', 'ticket utilisé non remboursable');
select th.check_true(public.tp_refund(th.id('p3')) = 700 and th.bal(2) = 96600, 'pass futur remboursé');
select th.pshift('p4', -31); select public.tp_sweep();
select th.check_true(th.pst('p4') = 'rembourse' and th.bal(2) = 96800, 'ticket jamais utilisé : rendu après 30 jours');
select th.keep('p5', public.tp_buy('jour', th.u(1)::uuid, null, 700));
select public.tp_sweep();
select th.check_true(th.bal(1) = 3040 + 665 and th.pst('p5') = 'valide', 'pass du jour : versé à l''opérateur dès son premier jour');
select th.pshift('p5', -1); select public.tp_sweep();
select th.check_true(th.pst('p5') = 'expire' and th.bal(1) = 3705, 'pass terminé : expiré, pas de second versement');

-- ===== Modification, suspension, droits =====
select th.expect_error(format($q$select public.tp_update_line(%L, '05:00', '22:00', 5, true, 50, true)$q$, th.id('l1')), 'Rôle Opérateur', 'un voyageur ne modifie pas une ligne');
select th.as_user(th.u(1));
select public.tp_update_line(th.id('l2'), '05:00', '22:00', 15, false, 350, false);
select th.check_true((select count(*) from public.tp_passages('Yopougon')) = 0, 'ligne mise hors service : retirée des horaires');
select public.tp_update_line(th.id('l2'), '05:00', '22:00', 15, false, 350, true);
select th.check_true((select bool_and(extract(isodow from t at time zone 'Africa/Abidjan') < 6) from public.tp_passages('Yopougon') p, unnest(p.next_at) t), 'ligne de semaine : aucun passage le week-end');
select th.expect_error($q$update public.tp_lines set official = true$q$, 'permission denied', 'écriture directe interdite');
select th.expect_error(format($q$select public.tp_pay_operator(%L)$q$, th.id('p2')), 'permission denied', 'versement interne non appelable');
select th.as_user(th.u(9)); select public.decide_role(th.u(1)::uuid, 'operateur_tp', 'suspendu', 'test');
reset role; set role anon; select th.as_user(null);
select th.check_true((select count(*) from public.tp_lines) = 0 and (select count(*) from public.tp_passages('Plateau')) = 0, 'opérateur suspendu : lignes masquées');
select th.check_true((select count(*) from public.colis_track('X')) = 0 and (select count(*) from public.fret_track('X')) = 0, 'suivi public colis et fret toujours ouvert');
reset role;
select th.check_true(
  not exists (select 1 from public.wallets w where w.balance_fcfa <> (select coalesce(sum(e.amount_fcfa), 0) from public.wallet_entries e where e.profile_id = w.profile_id)),
  'cohérence globale : chaque solde = somme de son journal');
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 8 PASSENT ==='; end $$;
