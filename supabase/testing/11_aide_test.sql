-- Tests réels du Lot 11 (Aide).
set client_min_messages to notice;
reset role;
drop schema if exists th cascade;
create schema th;
grant usage on schema th to anon, authenticated;

create function th.u(n int) returns text language sql immutable as $$ select '00000000-0000-0000-0000-00000000111' || n::text $$;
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

insert into auth.users (id, email, raw_user_meta_data)
select th.u(n)::uuid, 'aide' || n || '@test.ci', jsonb_build_object('full_name', nm, 'terms_version', v)
from (values (1,'Usager A','v1'),(2,'Usager B',null),(8,'Finance',null),(9,'Admin11',null)) x(n, nm, v);
update public.profiles set staff_role = 'admin' where id = th.u(9)::uuid;
update public.profiles set staff_role = 'finance' where id = th.u(8)::uuid;
select th.check_true((select terms_version = 'v1' and terms_accepted_at is not null from public.profiles where id = th.u(1)::uuid) and (select terms_accepted_at is null from public.profiles where id = th.u(2)::uuid), 'acceptation des conditions enregistrée à l''inscription');
select th.check_true((select count(*) from public.wallets where profile_id = th.u(1)::uuid) = 1, 'inscription : Wallet toujours créé');

set role anon; select th.as_user(null);
select th.expect_error($q$select public.sup_create('autre', 'Je ne peux plus me connecter', null, 'Awa', 'abc')$q$, 'téléphone ou un e-mail', 'visiteur : contact valide exigé');
select th.expect_error($q$select public.sup_create('autre', 'court', null, 'Awa', '0701020304')$q$, '10 à 2 000', 'message trop court');
select th.expect_error($q$select public.sup_create('pub', 'Un message assez long', null, 'Awa', '0701020304')$q$, 'sujet', 'sujet inconnu refusé');
select th.check_true(public.sup_create('compte', 'Je ne peux plus me connecter', null, 'Awa', '0701020304') like 'AID-%', 'visiteur : demande envoyée');
select public.sup_create('compte', 'Je ne peux plus me connecter', null, 'Awa', '0701020304'); select public.sup_create('compte', 'Je ne peux plus me connecter', null, 'Awa', '0701020304');
select th.expect_error($q$select public.sup_create('compte', 'Je ne peux plus me connecter', null, 'Awa', '0701020304')$q$, 'Trop de messages', 'même contact : 3 par jour');
select th.expect_error($q$select * from public.support_tickets$q$, 'permission denied', 'visiteur : demandes illisibles');

reset role; set role authenticated; select th.as_user(th.u(1));
select public.sup_create('reservation', 'Mon colis n''est pas arrivé', 'tvc-123');
reset role; select th.keep('t', (select id from public.support_tickets where profile_id = th.u(1)::uuid)); select th.keep('v', (select min(id::text)::uuid from public.support_tickets where profile_id is null));
set role authenticated; select th.as_user(th.u(1));
select th.check_true((select count(*) = 1 and min(service_ref) = 'TVC-123' and min(contact_name) = 'Usager A' from public.support_tickets), 'l''usager ne voit que sa demande');
select th.as_user(th.u(2));
select th.check_true((select count(*) from public.support_tickets) = 0 and (select count(*) from public.support_messages) = 0, 'un autre usager ne voit rien');
select th.expect_error(format($q$select public.sup_reply(%L, 'coucou')$q$, th.id('t')), 'introuvable', 'ni n''y répond');
select th.expect_error(format($q$select public.sup_close(%L)$q$, th.id('t')), 'introuvable', 'ni ne la ferme');
select th.as_user(th.u(8));
select th.check_true((select count(*) from public.support_tickets) = 0, 'finance : pas d''accès aux messages');
select th.as_user(th.u(9));
select th.check_true((select count(*) from public.support_tickets where id = th.id('t')) = 1, 'le modérateur voit les demandes');
select public.sup_reply(th.id('t'), 'Nous vérifions avec la gare.');
select th.expect_error(format($q$select public.sup_reply(%L, 'Bonjour')$q$, th.id('v')), 'pas de compte', 'visiteur sans compte : l''équipe est prévenue de le contacter');
select th.as_user(th.u(1));
select th.check_true((select status = 'repondue' and not seen from public.support_tickets), 'réponse signalée à l''usager');
select public.sup_mark_seen();
select th.check_true((select seen from public.support_tickets), 'signalée une seule fois');
select th.expect_error($q$select author_id from public.support_messages$q$, 'permission denied', 'l''identité de l''agent n''est pas exposée');
select public.sup_reply(th.id('t'), 'Merci');
select th.check_true((select status = 'ouverte' from public.support_tickets) and (select count(*) from public.support_messages) = 3, 'nouveau message : la demande revient à l''équipe');
select public.sup_close(th.id('t'));
select th.expect_error(format($q$select public.sup_reply(%L, 'Encore')$q$, th.id('t')), 'terminée', 'demande terminée : plus de message');
select th.expect_error($q$update public.support_tickets set status = 'ouverte'$q$, 'permission denied', 'écriture directe interdite');
select th.expect_error($q$update public.profiles set terms_version = 'x'$q$, 'permission denied', 'acceptation non modifiable');
reset role;
do $$ begin raise notice '=== TOUS LES TESTS DU LOT 11 PASSENT ==='; end $$;
