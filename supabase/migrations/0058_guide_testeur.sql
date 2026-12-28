-- Lot 56 : guide du testeur, et identité d'essai sans vrai papier.
-- L'identité d'essai ne touche jamais « id_verified » : elle n'ouvre ni rôle, ni badge, ni trajet entre femmes, ni voiture d'une vraie personne.
-- Elle ne compte plus dès que les paiements quittent le mode essai ou que les comptes fictifs sont effacés.
alter table public.profiles add column if not exists id_test boolean not null default false;

create or replace function public.id_test_ok(p_uid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select id_test from public.profiles where id = p_uid), false) and exists (select 1 from public.pay_config where mode = 'essai') and cardinality(public.sim_ids()) > 0
$$;
create or replace function public.guide_steps(p_uid uuid) returns table (step text, state text)
language sql stable security definer set search_path = public as $$
  with ops as (select service, bool_or(f.state = 'termine') fini, bool_or(f.state = 'en_cours') open from public.fin_ops f where f.payer_id = p_uid group by service)
  select k.step, case when k.step in ('recharge', 'retrait') then case when exists (select 1 from public.pay_orders o where o.profile_id = p_uid and o.kind = k.step and o.status = 'reussi') then 'fait' when exists (select 1 from public.pay_orders o where o.profile_id = p_uid and o.kind = k.step and o.status not in ('echoue', 'annule', 'expire')) then 'en_cours' else 'a_faire' end
    when k.step = 'avis' then case when exists (select 1 from public.support_tickets t where t.profile_id = p_uid and t.category = 'probleme') then 'fait' else 'a_faire' end
    when o.fini then 'fait' when o.open or (k.step = 'fret' and exists (select 1 from public.fret_missions m where m.shipper_id = p_uid and m.status = 'disponible')) then 'en_cours' else 'a_faire' end
  from unnest(array['recharge', 'vtc', 'autocar', 'covoiturage', 'colis', 'location', 'fret', 'transports', 'retrait', 'avis']) with ordinality k(step, n) left join ops o on o.service = k.step order by k.n
$$;
create or replace function public.guide_mine() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  return jsonb_build_object('identity', case when (select id_verified from public.profiles where id = auth.uid()) then 'vraie' when public.id_test_ok(auth.uid()) then 'essai' else 'aucune' end,
    'open', (select mode = 'essai' from public.pay_config) and cardinality(public.sim_ids()) > 0, 'sim', (select sim and mode = 'essai' from public.pay_config),
    'steps', (select jsonb_object_agg(g.step, g.state) from public.guide_steps(auth.uid()) g));
end;
$$;
create or replace function public.guide_identity() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Connexion requise'; end if;
  if not exists (select 1 from public.pay_config where mode = 'essai') or cardinality(public.sim_ids()) = 0 then raise exception 'La période d''essai est terminée'; end if;
  update public.profiles set id_test = true where id = auth.uid() and status = 'actif' and not id_verified;
  if not found then raise exception 'Votre identité est déjà vérifiée'; end if;
end;
$$;

do $$
declare d text; n text; f record;
begin
  -- Louer : l'identité d'essai suffit seulement pour une voiture fictive.
  d := pg_get_functiondef('public.rental_request(uuid, date, date, boolean, text, boolean, integer)'::regprocedure);
  n := replace(d, 'if not exists (select 1 from public.profiles where id = v_uid and id_verified) then raise', 'if not exists (select 1 from public.profiles where id = v_uid and id_verified) and public.id_test_ok(v_uid) then
    if not exists (select 1 from public.rental_vehicles t where t.id = p_vehicle and t.owner_id = any(public.sim_ids())) then raise exception ''Cette voiture appartient à une vraie personne : avec l''''identité d''''essai, choisissez une annonce « (essai) »''; end if;
  elsif not exists (select 1 from public.profiles where id = v_uid and id_verified) then raise');
  if n = d then raise exception 'Lot 56 : rental_request n''a pas été corrigée'; end if; execute n;
  -- Retirer de l'argent fictif.
  d := pg_get_functiondef('public.pay_withdraw(text, integer, text, uuid)'::regprocedure);
  n := replace(d, 'if not (select id_verified from public.profiles where id = auth.uid()) then', 'if not (select id_verified from public.profiles where id = auth.uid()) and not public.id_test_ok(auth.uid()) then');
  if n = d then raise exception 'Lot 56 : pay_withdraw n''a pas été corrigée'; end if; execute n;
  -- Retours : où en est chaque testeur dans le guide.
  d := pg_get_functiondef('public.err_board()'::regprocedure);
  n := replace(d, 't.category = ''probleme'') bugs', 't.category = ''probleme'') bugs, (select count(*) from public.guide_steps(p.id) g where g.state <> ''a_faire'') steps');
  if n = d then raise exception 'Lot 56 : err_board n''a pas été corrigée'; end if; execute n;
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('id_test_ok', 'guide_steps', 'guide_mine', 'guide_identity') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname in ('guide_mine', 'guide_identity') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
