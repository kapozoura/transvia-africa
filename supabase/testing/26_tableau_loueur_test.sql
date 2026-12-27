-- Tests réels du Lot 25 (tableau de bord du loueur, dates bloquées, bilan du locataire).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000209' || n::text $$;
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

insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'tab' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225070888888' || n) from (values (1,'Loueur Tab'),(2,'Locataire Tab'),(3,'Autre Loueur')) x(n, nm);
insert into public.profile_roles (profile_id, role, status) values (th.u(1)::uuid, 'loueur', 'actif'), (th.u(3)::uuid, 'loueur', 'actif');
update public.profiles set id_verified = true where id = th.u(2)::uuid;
select public.wallet_post(th.u(2)::uuid, 1000000, 'recharge_simulee', 'essai', null);
insert into public.rental_vehicles (id, owner_id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, status, created_at) values
  (th.u(4)::uuid, th.u(1)::uuid, 'voiture', 'TAB 1', 'Yaris', 'Bouaké', 'Centre', 20000, 50000, 'publiee', now() - interval '400 days'),
  (th.u(5)::uuid, th.u(1)::uuid, 'voiture', 'TAB 2', 'Duster', 'Bouaké', 'Centre', 30000, 50000, 'publiee', now() - interval '400 days'),
  (th.u(6)::uuid, th.u(3)::uuid, 'voiture', 'TAB 3', 'Accent', 'Bouaké', 'Centre', 25000, 0, 'publiee', now() - interval '400 days');
-- passé : 3 jours finis il y a 5 jours (54 000 net), une annulation tardive (9 000), une refusée, une expirée, une en retard de retour
insert into public.rental_bookings (ref, vehicle_id, owner_id, renter_id, start_date, end_date, with_driver, rental_fcfa, deposit_fcfa, handover_code, status, rental_refund_fcfa, deposit_kept_fcfa, owner_net_fcfa, commission_fcfa, owner_stars, created_at, updated_at) values
  ('T1', th.u(4)::uuid, th.u(1)::uuid, th.u(2)::uuid, current_date - 7, current_date - 5, false, 60000, 50000, '1', 'terminee', 0, 10000, 54000, 6000, 4, now() - interval '9 days', now() - interval '5 days'),
  ('T2', th.u(4)::uuid, th.u(1)::uuid, th.u(2)::uuid, current_date - 3, current_date - 3, false, 20000, 50000, '1', 'annulee', 10000, 0, 9000, 1000, null, now() - interval '4 days', now() - interval '3 days'),
  ('T3', th.u(4)::uuid, th.u(1)::uuid, th.u(2)::uuid, current_date - 2, current_date - 2, false, 20000, 0, '1', 'refusee', 20000, 0, 0, 0, null, now() - interval '3 days', now() - interval '3 days'),
  ('T4', th.u(4)::uuid, th.u(1)::uuid, th.u(2)::uuid, current_date - 2, current_date - 2, false, 20000, 0, '1', 'expiree', 20000, 0, 0, 0, null, now() - interval '3 days', now() - interval '2 days'),
  ('T5', th.u(5)::uuid, th.u(1)::uuid, th.u(2)::uuid, current_date - 4, current_date - 2, false, 90000, 0, '1', 'en_cours', 0, 0, 0, 0, null, now() - interval '5 days', now() - interval '4 days'),
  ('T6', th.u(4)::uuid, th.u(1)::uuid, th.u(2)::uuid, current_date - 25, current_date - 24, false, 40000, 0, '1', 'terminee', 0, 0, 36000, 4000, null, now() - interval '26 days', now() - interval '15 days'),
  ('T7', th.u(6)::uuid, th.u(3)::uuid, th.u(2)::uuid, current_date - 5, current_date - 5, false, 25000, 0, '1', 'terminee', 0, 0, 22500, 2500, null, now() - interval '6 days', now() - interval '5 days');
insert into public.rental_blocks (vehicle_id, start_date, end_date) values (th.u(4)::uuid, current_date - 6, current_date - 1);

set role anon;
select th.expect_error('select public.rental_dashboard(current_date, current_date)', 'permission denied', 'visiteur : tableau refusé');
select th.expect_error('select * from public.rental_my_year(2026)', 'permission denied', 'visiteur : bilan refusé');
set role authenticated;
select th.as_user(th.u(1));
create temp table d as select public.rental_dashboard(current_date - 9, current_date) j;
select th.check_true((select (j->>'net')::int = 63000 and (j->>'kept')::int = 10000 and (j->>'commission')::int = 7000 from d), 'gains, dédommagement et commission de la période');
select th.check_true((select (j->>'before')::int = 36000 from d), 'période précédente de même durée');
select th.check_true((select (j->>'coming')::int = 81000 from d), 'à venir : location en cours, commission déduite');
select th.check_true((select (j->>'asked')::int = 5 and (j->>'accepted')::int = 2 and (j->>'refused')::int = 1 and (j->>'expired')::int = 1 from d), 'demandes acceptées, refusées et sans réponse');
select th.check_true((select c->>'days_rented' = '3' and c->>'days_open' = '6' and c->>'trips' = '1' and (c->>'stars')::numeric = 4 from d, jsonb_array_elements(j->'cars') c where c->>'plate' = 'TAB 1'), 'occupation : 3 jours loués sur 6 (4 jours bloqués retirés)');
select th.check_true((select c->>'days_rented' = '5' and c->>'days_open' = '10' from d, jsonb_array_elements(j->'cars') c where c->>'plate' = 'TAB 2'), 'véhicule rendu en retard : compté loué jusqu''à aujourd''hui');
select th.check_true((select jsonb_array_length(j->'cars') = 2 and j::text not like '%TAB 3%' and j::text not like '%T7%' from d), 'rien d''un autre loueur');
select th.check_true((select jsonb_array_length(j->'months') = 12 and (select sum((m->>'value')::int) from jsonb_array_elements(j->'months') m) = 109000 from d), 'douze mois, total exact');
select th.expect_error('select public.rental_dashboard(current_date, current_date - 1)', 'Période invalide', 'période à l''envers');
select th.expect_error('select public.rental_dashboard(current_date - 400, current_date)', 'Période invalide', 'plus d''un an');
select th.expect_error('select public.rental_dashboard(null, current_date)', 'Période invalide', 'date vide');
select th.check_true((public.rental_dashboard(current_date + 3, current_date + 9)->'cars'->0->>'days_open') = '0', 'période future : aucun jour compté');

-- ===== Dates bloquées =====
select th.keep('k', public.rental_block_add(th.u(4)::uuid, current_date + 10, current_date + 12, ' Mariage '));
select th.check_true((select c->>'state' = 'bloque' and c->>'label' = 'Mariage' from jsonb_array_elements(public.rental_dashboard(current_date, current_date)->'calendar') c where c->>'block' = th.id('k')::text), 'le blocage est dans le calendrier');
select th.expect_error(format('select public.rental_block_add(%L, current_date + 12, current_date + 14)', th.u(4)), 'déjà bloquées', 'blocages qui se chevauchent');
select th.expect_error(format('select public.rental_block_add(%L, current_date - 1, current_date + 1)', th.u(4)), 'Dates invalides', 'blocage dans le passé');
select th.expect_error(format('select public.rental_block_add(%L, current_date + 360, current_date + 370)', th.u(4)), 'Un an', 'blocage trop lointain');
select th.expect_error(format('select public.rental_block_add(%L, current_date + 20, current_date + 20, %L)', th.u(4), repeat('x', 81)), '80 caractères', 'raison trop longue');
select th.expect_error(format('select public.rental_block_add(%L, current_date + 20, current_date + 20)', th.u(6)), 'introuvable', 'véhicule d''un autre');
select th.expect_error(format('select public.rental_block_add(%L, current_date, current_date)', th.u(5)), 'Une location ou une demande', 'véhicule pas encore rendu : blocage refusé');
select th.expect_error('select * from public.rental_blocks', 'permission denied', 'lecture directe interdite');
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.rental_search('Bouaké', current_date + 12, current_date + 13) where model = 'Yaris') = 0, 'véhicule bloqué : absent de la recherche');
select th.check_true((select count(*) from public.vis_rentals('Bouaké', current_date + 11, current_date + 11) where model = 'Yaris') = 0, 'véhicule bloqué : absent de la recherche sans compte');
select th.expect_error(format($q$select public.rental_request(%L, current_date + 12, current_date + 13, false, 'PC-12345', true, 90000)$q$, th.u(4)), 'déjà réservé', 'réservation refusée sur des dates bloquées');
select th.keep('b', public.rental_request(th.u(4)::uuid, current_date + 13, current_date + 13, false, 'PC-12345', true, 70000));
select th.expect_error(format('select public.rental_block_remove(%L)', th.id('k')), 'introuvable', 'un tiers ne débloque pas');
select th.as_user(th.u(1));
select th.expect_error(format('select public.rental_block_add(%L, current_date + 13, current_date + 15)', th.u(4)), 'répondez-y', 'demande en attente : blocage refusé');
select public.rental_block_remove(th.id('k'));
select th.expect_error(format('select public.rental_block_remove(%L)', th.id('k')), 'introuvable', 'déjà débloqué');
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.rental_search('Bouaké', current_date + 11, current_date + 12) where model = 'Yaris') = 1, 'débloqué : de nouveau proposé');
-- blocage commencé : coupé à hier, jamais effacé
reset role; insert into public.rental_blocks (id, vehicle_id, start_date, end_date) values (th.u(7)::uuid, th.u(6)::uuid, current_date - 2, current_date + 2); set role authenticated;
select th.as_user(th.u(3)); select public.rental_block_remove(th.u(7)::uuid);
reset role; select th.check_true((select end_date = current_date - 1 from public.rental_blocks where id = th.u(7)::uuid), 'blocage commencé : arrêté hier'); set role authenticated;

-- ===== Bilan du locataire =====
select th.as_user(th.u(2));
select th.check_true((select sum(trips) = 3 and sum(days) = 6 and sum(spent_fcfa) = 135000 and sum(kept_fcfa) = 10000 from (select * from public.rental_my_year(extract(year from current_date)::int) union all select * from public.rental_my_year(extract(year from current_date)::int - 1)) x), 'bilan du locataire : remboursements déduits');
select th.as_user(th.u(1));
select th.check_true((select trips = 0 and spent_fcfa = 0 from public.rental_my_year(extract(year from current_date)::int)), 'le loueur n''a rien loué lui-même');
reset role; select set_config('request.jwt.claim.sub', '', false);
