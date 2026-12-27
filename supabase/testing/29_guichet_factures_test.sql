-- Tests réels du Lot 30 (guichet, bagages, file d'attente, facture d'entreprise).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000230' || n::text $$;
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

-- dernière notification d'une personne sur un dossier
create function th.last(n int, p_topic text) returns text language sql security definer as $$
  select title || ' | ' || body || ' | ' || link from public.notifications where profile_id = th.u(n)::uuid and topic like p_topic || '%' order by id desc limit 1 $$;
create function th.expect(n int, p_topic text, p_like text, p_label text) returns void language plpgsql as $$
begin
  if th.last(n, p_topic) ilike p_like then raise notice 'OK   %', p_label; else raise exception 'ECHEC % : reçu "%"', p_label, coalesce(th.last(n, p_topic), 'rien'); end if;
end $$;
grant execute on all functions in schema th to anon, authenticated;
-- 1 patronne d'entreprise, 2 collaborateur, 3 voyageur, 4 autre patron, 5 agent de gare, 6 patron de compagnie, 7 fondatrice, 8 finance, 9 admin
insert into auth.users (id, email, raw_user_meta_data) select th.u(n)::uuid, 'gui' || n || '@test.ci', jsonb_build_object('full_name', nm, 'phone', '+225073333444' || n) from (values (1,'Paule Trente'),(2,'Cedric Trente'),(3,'Vera Voyage'),(4,'Autre Trente'),(5,'Agent Trente'),(6,'Patron Trente'),(7,'Fonda Trente'),(8,'Fina Trente'),(9,'Admin Trente')) x(n, nm);
update public.profiles set staff_role = (array['fondateur', 'finance', 'admin'])[right(id::text, 1)::int - 6]::staff_role where id in (th.u(7)::uuid, th.u(8)::uuid, th.u(9)::uuid);
insert into public.profile_roles (profile_id, role, status) values (th.u(4)::uuid, 'compagnie', 'actif'), (th.u(6)::uuid, 'compagnie', 'actif');
select public.wallet_post(th.u(3)::uuid, 50000, 'recharge_simulee', 'essai', null);
insert into public.bus_companies (id, owner_id, name) values (th.u(6)::uuid, th.u(6)::uuid, 'Cie Trente'), (th.u(4)::uuid, th.u(4)::uuid, 'Cie Autre30'); insert into public.bus_staff (company_id, profile_id, role) values (th.u(6)::uuid, th.u(5)::uuid, 'gare');
insert into public.bus_vehicles (id, company_id, plate, model, seats, approved) select th.u(n)::uuid, th.u(6)::uuid, 'GUI' || n, 'Grand', 50, true from generate_series(1, 3) n;
insert into public.bus_departures (id, company_id, vehicle_id, origin, destination, departs_at, arrives_at, price_fcfa) select th.u(n)::uuid, th.u(6)::uuid, th.u(n)::uuid, 'Abidjan', 'Bouaké', now() + make_interval(mins => m), now() + make_interval(mins => m + 300), 6000 from (values (1, 60), (2, 3000), (3, 4500)) x(n, m);
create function th.two(a int, b int) returns jsonb language sql as $$ select jsonb_build_array(jsonb_build_object('seat', a, 'name', 'Ali Sans Compte', 'phone', '0700000001'), jsonb_build_object('seat', b, 'name', 'Mia Sans Compte')) $$;
create function th.b(p_k text) returns public.bus_bookings language sql security definer as $$ select b from public.bus_bookings b where id = th.id(p_k) $$;
create function th.bag(p_k text, n int) returns text language sql security definer as $$ select code from public.bus_bags where booking_id = th.id(p_k) order by tagged_at, code offset n - 1 limit 1 $$;
create function th.code(p_k text) returns text language sql security definer as $$ select code from public.bus_booking_seats where booking_id = th.id(p_k) order by seat_no limit 1 $$;
create function th.gap() returns bigint language sql security definer as $$ select 0::bigint $$;
create temp table g0 (g bigint); grant all on g0 to authenticated;
grant execute on all functions in schema th to anon, authenticated;
set role authenticated; select th.as_user(th.u(7)); insert into g0 select gap_fcfa from public.fin_overview();

-- ===== Guichet =====
select th.as_user(th.u(5)); select th.expect_error($q$select public.bus_desk_sell(th.u(1)::uuid, th.two(2, 3), 1)$q$, 'Wallet de la compagnie insuffisant pour la commission (1120', 'pas de vente sans de quoi payer la commission');
reset role; select public.wallet_post(th.u(6)::uuid, 10000, 'recharge_simulee', 'essai', null); set role authenticated;
select th.as_user(th.u(4)); select th.expect_error($q$select public.bus_desk_sell(th.u(1)::uuid, th.two(2, 3), 0)$q$, 'Réservé à l''équipe', 'une autre compagnie ne vend pas'); select th.as_user(th.u(3)); select th.expect_error($q$select public.bus_desk_sell(th.u(1)::uuid, th.two(2, 3), 0)$q$, 'Réservé à l''équipe', 'ni un voyageur');
select public.bus_hold(th.u(1)::uuid, array[7]);
select th.as_user(th.u(5)); select th.expect_error($q$select public.bus_desk_sell(th.u(1)::uuid, th.two(7, 3), 0)$q$, 'en cours de réservation', 'siège gardé par un client en ligne : pas vendu'); select th.expect_error($q$select public.bus_desk_sell(th.u(1)::uuid, th.two(3, 3), 0)$q$, 'en double', 'siège en double'); select th.expect_error($q$select public.bus_desk_sell(th.u(1)::uuid, '[{"seat": 3, "name": " "}]', 0)$q$, 'Nom', 'nom obligatoire');
select th.keep('A', public.bus_desk_sell(th.u(1)::uuid, th.two(2, 3), 1)); select th.check_true((th.b('A')).cash_fcfa = 14000 and (th.b('A')).total_fcfa = 0 and (th.b('A')).passenger_id is null and (th.b('A')).desk_by = th.u(5)::uuid, 'billet vendu en espèces : 14 000 FCFA');
select th.check_true(th.bal(6) = 8880, 'commission de 1 120 FCFA prise à la compagnie'); select th.check_true(th.last(6, 'autocar:' || th.id('A')) is null, 'pas de notification pour sa propre vente'); select th.expect_error($q$select public.bus_desk_sell(th.u(1)::uuid, th.two(3, 4), 0)$q$, 'vient d''être réservé', 'siège déjà vendu');
select th.as_user(th.u(3)); select th.expect_error($q$select public.bus_book(th.u(1)::uuid, th.two(2, 5), 0)$q$, 'vient d''être réservé', 'plus en vente en ligne'); select th.keep('W', public.bus_book(th.u(1)::uuid, '[{"seat": 7, "name": "Vera"}]', 0)); select th.check_true((select count(*) = 1 from public.bus_my_bookings()), 'le voyageur ne voit que son billet');
select th.as_user(th.u(5)); select th.check_true(public.bus_desk_find((th.b('A')).ref) = th.id('A') and public.bus_desk_find(th.code('W')) = th.id('W') and public.bus_desk_find('RIEN') is null, 'billet retrouvé par référence ou QR code'); select th.check_true((public.bus_desk_ticket(th.id('A'))->>'cash')::int = 14000 and jsonb_array_length(public.bus_desk_ticket(th.id('A'))->'seats') = 2, 'fiche du billet'); select th.as_user(th.u(4)); select th.check_true(public.bus_desk_ticket(th.id('A')) is null and public.bus_desk_find((th.b('A')).ref) is null, 'invisible pour une autre compagnie');

-- ===== Bagages =====
select th.as_user(th.u(5)); select th.check_true(public.bus_bag_add(th.id('A'), 3) = 0, 'trois bagages compris (deux voyageurs, un en plus)'); select th.expect_error($q$select public.bus_bag_add(th.id('A'), 1)$q$, '1 bagage(s) en plus à payer : 2000 FCFA', 'le quatrième est payant'); select th.check_true(public.bus_bag_add(th.id('A'), 1, true) = 2000 and (th.b('A')).cash_fcfa = 16000 and th.bal(6) = 8720, 'payé en espèces, commission de 160 FCFA');
select th.check_true(public.bus_bag_add(th.id('W'), 2, true) = 2000 and (th.b('W')).desk_fee_fcfa = 160 and (th.b('W')).total_fcfa = 6000, 'bagage en plus sur un billet acheté en ligne'); select th.expect_error($q$select public.bus_bag_return(th.bag('A', 1), 'TVB-FAUX')$q$, 'ne correspond pas', 'mauvais billet : bagage gardé');
select public.bus_bag_load(th.bag('A', 1)); select th.expect_error($q$select public.bus_bag_load(th.bag('A', 1))$q$, 'déjà en soute', 'une seule fois'); select th.check_true((select state = 'charge' and names = 'Ali Sans Compte, Mia Sans Compte' from public.bus_bag_info(th.bag('A', 1))), 'étiquette lue'); select th.as_user(th.u(4)); select th.check_true((select count(*) = 0 from public.bus_bag_info(th.bag('A', 1))), 'illisible pour une autre compagnie');
select th.as_user(th.u(3)); select th.check_true((select count(*) = 2 from public.bus_my_bags(th.id('W'))) and (select count(*) = 0 from public.bus_my_bags(th.id('A'))), 'le voyageur suit ses bagages, pas ceux des autres');
select th.as_user(th.u(5)); select th.check_true((select tickets = 1 and seats = 2 and bags = 2 and cash_fcfa = 18000 and fee_fcfa = 1440 and who = 'Agent Trente' from public.bus_desk_report((now() at time zone 'Africa/Abidjan')::date)), 'caisse du jour : 18 000 FCFA');

-- Annulation, départ, arrivée
select th.keep('C', public.bus_desk_sell(th.u(2)::uuid, th.two(2, 3), 0)); select th.check_true(th.bal(6) = 7600, 'deuxième vente'); select th.expect_error($q$select public.bus_desk_cancel(th.id('W'))$q$, 'payé en ligne', 'billet en ligne : pas annulé au guichet'); select th.check_true(public.bus_desk_cancel(th.id('C')) = 12000 and th.bal(6) = 8560 and (th.b('C')).cash_fcfa = 0 and (th.b('C')).status = 'annule', 'annulé : commission rendue');
select th.keep('E', public.bus_desk_sell(th.u(2)::uuid, th.two(2, 3), 0)); select th.as_user(th.u(6)); select public.bus_cancel_departure(th.u(2)::uuid); select th.check_true(th.bal(6) = 8560 and (th.b('E')).status = 'annule_compagnie', 'départ annulé : commission rendue');
select th.as_user(th.u(7)); select th.check_true((select gap_fcfa = (select g from g0) and entries_gap_fcfa is not null from public.fin_overview()), 'comptabilité juste, guichet compris'); select th.as_user(th.u(5)); select public.bus_board_code(th.code('A')); select public.bus_start_departure(th.u(1)::uuid); select th.expect_error($q$select public.bus_bag_add(th.id('A'), 1, true)$q$, 'Trop tard', 'parti : plus de bagage'); select th.expect_error($q$select public.bus_bag_return(th.bag('A', 1), (th.b('A')).ref)$q$, 'pas encore arrivé', 'en route : rien à rendre');
select public.bus_complete_departure(th.u(1)::uuid); select th.check_true((th.b('A')).status = 'arrive' and (th.b('W')).company_net_fcfa = 5520 and th.bal(6) = 8560 + 5520, 'arrivée : seul le billet en ligne est versé'); select th.expect_error($q$select public.bus_bag_return(th.bag('A', 1), th.code('W'))$q$, 'ne correspond pas', 'le bagage d''un autre'); select public.bus_bag_return(th.bag('A', 1), th.code('A')); select th.expect_error($q$select public.bus_bag_return(th.bag('A', 1), th.code('A'))$q$, 'déjà rendu', 'rendu une seule fois'); select th.check_true((select count(*) filter (where returned_at is null) = 5 from public.bus_bag_list(th.u(1)::uuid)), 'cinq bagages encore à rendre');
select th.as_user(th.u(7)); select th.check_true((select gap_fcfa = (select g from g0) from public.fin_overview()), 'toujours juste après l''arrivée');

-- ===== File d'attente =====
select th.as_user(th.u(3)); select th.expect_error($q$select public.queue_open('Abidjan', true)$q$, 'Réservé', 'un voyageur n''ouvre pas de file'); select th.as_user(th.u(5)); select th.keep('Q', public.queue_open('Abidjan', true)); select th.check_true(public.queue_take(th.id('Q'), 'billet') = 1 and public.queue_take(th.id('Q'), 'colis') = 2, 'la gare donne des numéros');
select th.as_user(th.u(3)); select th.check_true(public.queue_take(th.id('Q'), 'billet') = 3, 'numéro pris depuis son téléphone'); select th.expect_error($q$select public.queue_take(th.id('Q'), 'colis')$q$, 'déjà un numéro', 'un seul à la fois'); select th.check_true((select number = 3 and ahead = 2 from public.queue_my_ticket(th.id('Q'))), 'deux personnes avant'); select th.expect_error($q$select public.queue_next(th.id('Q'), '1')$q$, 'Réservé', 'un voyageur n''appelle pas');
select th.as_user(th.u(5)); select th.check_true(public.queue_next(th.id('Q'), '1') = 1, 'premier appelé'); select th.expect(3, 'file:', 'Bientôt votre tour | Numéro 3%', 'prévenu : bientôt'); select th.check_true(public.queue_next(th.id('Q'), '2', 'billet') = 3, 'guichet 2 : billets seulement'); select th.expect(3, 'file:', 'C''est votre tour : guichet 2 | Numéro 3 | /file/%', 'prévenu : à son tour');
select th.as_user(null); set role anon; select th.check_true((select company = 'Cie Trente' and waiting = 1 and called->0->>'number' = '3' and called->0->>'desk' = '2' and jsonb_array_length(called) = 2 from public.queue_board(th.id('Q'))), 'écran public : des numéros'); select th.expect_error($q$select public.queue_take(th.id('Q'), 'colis')$q$, 'permission denied', 'pas de numéro sans compte'); set role authenticated;
select th.as_user(th.u(5)); select public.queue_close(th.id('Q'), '2', false); select th.check_true(public.queue_next(th.id('Q'), '1') = 2 and public.queue_next(th.id('Q'), '1') is null, 'file vidée'); select th.check_true((select waiting = 0 and served = 2 from public.queue_mine()), 'deux servis, un absent'); select th.as_user(th.u(3)); select public.queue_take(th.id('Q'), 'autre'); select public.queue_leave(th.id('Q')); select th.expect_error($q$select public.queue_leave(th.id('Q'))$q$, 'pas de numéro', 'déjà quittée'); select th.as_user(th.u(5)); select public.queue_open('Abidjan', false); select th.expect_error($q$select public.queue_take(th.id('Q'), 'billet')$q$, 'fermée', 'file fermée');

-- ===== Facture d'entreprise =====
select th.as_user(th.u(1)); select th.expect_error($q$select public.corp_credit_ask(100000, 'Déplacements')$q$, 'propriétaire de l''entreprise', 'sans entreprise'); select public.fret_company_save('Usine Trente', null); select th.keep('c', (select id from public.corp_accounts())); select th.expect_error($q$select public.corp_credit_ask(100000, 'Déplacements')$q$, 'vérifier votre identité', 'identité obligatoire');
reset role; update public.profiles set id_verified = true where id = th.u(1)::uuid; set role authenticated; select public.fret_company_invite('gui2@test.ci', 100000); select th.as_user(th.u(2)); select public.fret_company_answer(th.id('c'), true);
create function pg_temp.bus(p_seat int) returns jsonb language sql as $$ select jsonb_build_object('p_departure', th.u(3), 'p_seats', jsonb_build_array(jsonb_build_object('seat', p_seat, 'name', 'Cedric')), 'p_baggage_extra', 0) $$;
select th.expect_error($q$select public.corp_order(th.id('c'), 'autocar', pg_temp.bus(2), '')$q$, 'Solde Wallet de l''entreprise insuffisant', 'sans facturation : le Wallet vide bloque');
select th.as_user(th.u(1)); select public.corp_credit_ask(100000, 'Déplacements des équipes'); select th.expect(8, 'facturation:', 'Facturation en fin de mois demandée | Usine Trente%/admin/finance', 'la Finance est prévenue'); select th.check_true(th.last(9, 'facturation:') is null, 'pas l''Admin'); select th.as_user(th.u(9)); select th.expect_error($q$select public.corp_credit_set(th.id('c'), 15000, null)$q$, 'Réservé à la Finance', 'l''Admin n''accorde pas'); select th.expect_error('select * from public.corp_credit_list()', 'Réservé à la Finance', 'ni ne voit');
select th.as_user(th.u(8)); select th.expect_error($q$select public.corp_credit_set(th.id('c'), 0, '')$q$, 'Motif', 'refus motivé'); select public.corp_credit_set(th.id('c'), 15000, null); select th.expect(1, 'facturation:', 'Facturation en fin de mois accordée%', 'l''entreprise est prévenue');
select th.as_user(th.u(2)); select th.check_true(public.corp_order(th.id('c'), 'autocar', pg_temp.bus(2), '')->>'status' = 'fait', 'achat sans argent sur le Wallet'); select th.check_true(public.corp_order(th.id('c'), 'autocar', pg_temp.bus(3), '')->>'status' = 'fait', 'un deuxième'); select th.check_true(th.bal(1) = 0 and th.bal(2) = 0, 'Wallets inchangés'); select th.expect_error($q$select public.corp_order(th.id('c'), 'autocar', pg_temp.bus(6), '')$q$, 'insuffisant', 'plafond atteint'); select th.check_true(public.corp_credit_state(th.id('c')) is null, 'un collaborateur ne voit pas la facturation');
select th.as_user(th.u(1)); select th.check_true((public.corp_credit_state(th.id('c'))->>'left')::int = 3000 and (public.corp_credit_state(th.id('c'))->>'open')::int = 12000, 'reste 3 000 FCFA de plafond'); select th.as_user(th.u(7)); select th.check_true((select gap_fcfa = (select g from g0) and credit_fcfa = 12000 from public.fin_overview()), 'comptabilité juste : 12 000 FCFA avancés');
select th.as_user(th.u(2)); begin; select public.bus_cancel_booking((select id from public.bus_my_bookings() where status = 'confirme' order by created_at limit 1)); commit; select th.as_user(th.u(1)); select th.check_true(th.bal(1) = 0 and th.bal(2) = 0 and (public.corp_credit_state(th.id('c'))->>'open')::int = 6000, 'billet annulé : retiré de la facture, pas d''argent créé');
reset role; select th.as_user(null); select th.check_true((select sum(amount_fcfa) = 6000 from public.corp_credit_moves), 'avoir enregistré'); select public.sys_tick(); select th.check_true((select count(*) = 0 from public.corp_invoices), 'pas de facture avant la fin du mois'); update public.corp_credit_moves set created_at = created_at - interval '1 month'; update public.corp_orders set created_at = created_at - interval '1 month' where company_id = th.id('c'); select public.sys_tick(); select public.sys_tick(); select th.check_true((select count(*) = 1 and min(number) ~ '^FAC-\d{6}-0001$' and min(due_on) = public.queue_today() + 15 from public.corp_invoices), 'une facture, une seule fois'); select th.expect(1, 'facture:', 'Facture à payer : 6 000 FCFA%/entreprise/facture/%', 'facture annoncée'); insert into th.ids select 'F', id from public.corp_invoices; set role authenticated;
select th.as_user(th.u(1)); select th.check_true(jsonb_array_length(public.corp_invoice_get(th.id('F'))->'lines') = 3 and (public.corp_invoice_get(th.id('F'))->>'left')::int = 6000, 'facture détaillée : deux achats, un avoir'); select th.expect_error($q$select public.corp_invoice_pay(th.id('F'))$q$, 'Solde Wallet insuffisant : il faut 6000', 'à payer avec le Wallet'); select th.as_user(th.u(2)); select th.check_true(public.corp_invoice_get(th.id('F')) is null, 'pas pour le collaborateur'); select th.expect_error($q$select public.corp_invoice_pay(th.id('F'))$q$, 'introuvable', 'ni à payer');
reset role; select th.as_user(null); update public.corp_invoices set due_on = public.queue_today() - 1; select public.sys_tick(); select public.sys_tick(); select th.expect(1, 'facture:', 'Facture en retard%', 'retard annoncé'); select th.expect(8, 'facture:', 'Facture impayée | Usine Trente%', 'et à la Finance'); set role authenticated; select th.as_user(th.u(1)); select th.check_true((public.corp_credit_state(th.id('c'))->>'left')::int = 0, 'facture en retard : plus de facturation'); select th.as_user(th.u(8)); select th.check_true((select late_fcfa = 6000 and used_fcfa = 6000 from public.corp_credit_list()), 'visible par la Finance');
reset role; select public.wallet_post(th.u(1)::uuid, 20000, 'recharge_simulee', 'essai', null); set role authenticated; select th.as_user(th.u(1)); select th.check_true(public.corp_invoice_pay(th.id('F')) = 6000 and th.bal(1) = 14000, 'facture payée'); select th.expect_error($q$select public.corp_invoice_pay(th.id('F'))$q$, 'déjà payée', 'une seule fois'); select th.check_true((public.corp_credit_state(th.id('c'))->>'left')::int = 15000, 'plafond retrouvé');
select th.as_user(th.u(2)); begin; select public.bus_cancel_booking((select id from public.bus_my_bookings() where status = 'confirme' order by created_at limit 1)); commit; select th.check_true(th.bal(1) = 20000, 'annulé après paiement : l''argent revient sur le Wallet'); select th.as_user(th.u(7)); select th.check_true((select gap_fcfa = (select g from g0) and credit_fcfa = 0 from public.fin_overview()), 'comptabilité juste à la fin');
select th.as_user(th.u(8)); select public.corp_credit_set(th.id('c'), 0, 'Fin d''essai'); select th.expect(1, 'facturation:', '%suspendue | Fin d''essai%', 'suspension annoncée');

-- ===== Droits =====
select th.expect_error('select * from public.corp_credit_moves', 'permission denied', 'journal des avances fermé'); select th.expect_error($q$select public.bus_desk_fee(th.u(6)::uuid, 1, '')$q$, 'permission denied', 'fonctions internes fermées'); select th.expect_error($q$select public.corp_credit_use(th.id('c'), th.u(1)::uuid, 1000, '')$q$, 'permission denied', 'pas d''avance à la main');
reset role; select th.check_true((select string_agg(distinct p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosecdef and has_function_privilege('anon', p.oid, 'execute') and p.prorettype <> 'trigger'::regtype) = 'colis_track,fret_track,growth_visit,queue_board,sec_shared,sup_create,svc_closed,tp_passages,tp_plan,tp_visible,vis_goods,vis_rentals,vis_trips,vis_vtc', 'fonctions ouvertes aux visiteurs : la liste prévue, plus l''écran de la gare');
drop schema th cascade;
select '=== LOT 30 : TOUS LES CONTRÔLES PASSENT ===' as resultat;
