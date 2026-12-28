-- À passer une seule fois, avant de brancher Supabase sur GitHub (Deploy to production).
-- L'historique de la base s'arrête à 0035, avec des numéros différents de ceux des fichiers : sans cette remise en ordre, Supabase refuserait d'avancer ou rejouerait les anciens changements.
-- Ne touche ni aux tables du site, ni aux données : seulement à la liste des changements déjà faits.
do $$
declare n int; last text;
begin
  -- Preuve que la base est bien au lot 50 et pas plus loin.
  if to_regclass('public.launch_marks') is null or to_regclass('public.pay_orders') is not null then raise exception 'La base n''est pas exactement au changement 0052 : rien n''a été modifié'; end if;
  update supabase_migrations.schema_migrations set version = left(name, 4), name = substr(name, 6) where version ~ '^20[0-9]{12}$' and name ~ '^00[0-9]{2}_';
  insert into supabase_migrations.schema_migrations (version, name) select left(x, 4), substr(x, 6) from unnest(array[
    '0036_guichet_factures', '0037_pays_garantie', '0038_confiance_pays', '0039_messages_vtc_colis', '0040_controle', '0041_droits_par_defaut', '0042_alertes', '0043_points_vtc', '0044_direct_vtc', '0045_lieux_colis_covoiturage',
    '0046_lieu_destinataire', '0047_sauvegarde', '0048_direct_colis_autocar', '0049_direct_covoiturage_fret', '0050_prevenez_moi', '0051_partenaires', '0052_pret_a_ouvrir']) x on conflict (version) do nothing;
  select count(*), max(version) into n, last from supabase_migrations.schema_migrations;
  if n <> 52 or last <> '0052' then raise exception 'Historique inattendu (% lignes, dernier %) : rien n''a été modifié', n, last; end if;
end $$;
