# Transvia Africa

Plateforme de mobilité et de logistique (autocar, covoiturage, VTC, colis, fret, location, transports publics).
Next.js 14 + Supabase + Vercel. L'ancienne maquette reste archivée dans `public/demo/` (non liée au site).

## Lot 1 — Compte unique, rôles, Wallet
- `supabase/migrations/0001_compte_unique.sql` : schéma, RPC et RLS.
- `supabase/testing/run_tests.sh` : 40+ tests de droits sur un Postgres 16 local.
- Pages : `/auth/login`, `/auth/signup`, `/compte`, `/wallet`, `/admin` (équipe).

## Lot 2 — Covoiturage (branche `lot-2-covoiturage`, basée sur le Lot 1)
- `supabase/migrations/0002_covoiturage.sql` : trajets, réservations, séquestre Wallet, commission 8 %, barème d'annulation (100 % / 50 % / 0 %), prix plafonné à 1,4 × le prix suggéré.
- Pages : `/covoiturage` (recherche et réservation), `/covoiturage/reservations`, `/covoiturage/conducteur`.
- Tests : `supabase/testing/02_covoiturage_test.sql` (rejoués par `run_tests.sh`).

## Mise en route
1. Créer un projet Supabase, exécuter `supabase/migrations/0001_compte_unique.sql` (SQL Editor).
2. Vercel → Settings → Environment Variables : `NEXT_PUBLIC_SUPABASE_URL` et `NEXT_PUBLIC_SUPABASE_ANON_KEY` (voir `.env.example`). Ne jamais publier la clé `service_role`.
3. Framework Preset Vercel : Next.js.
4. Premier administrateur : après inscription, dans le SQL Editor :
   `update public.profiles set staff_role = 'admin' where id = (select id from auth.users where email = 'VOTRE_EMAIL');`

## Lot 3 — Autocar
Migration `supabase/migrations/0003_autocar.sql` (tests : `supabase/testing/03_autocar_test.sql`).
Pages : `/autocar` (recherche), `/autocar/[id]` (plan des sièges), `/autocar/billets`, `/autocar/compagnie`, `/autocar/chauffeur`.
Les autocars doivent être approuvés par l'équipe Transvia dans `/admin`. Commission 8 %, paiement par Wallet en séquestre jusqu'à l'arrivée.

## Lot 4 — VTC
Migration `supabase/migrations/0004_vtc.sql` (tests : `supabase/testing/04_vtc_test.sql`).
Pages : `/vtc` (commande, suivi, notation), `/vtc/chauffeur` (véhicules, en ligne, demandes, course). Véhicules approuvés dans `/admin`.
Tarif 600 + 250 FCFA/km (min 1 000), 6 catégories, paiement Wallet en séquestre, code de prise en charge, commission 8 %.

## Lot 5 — Colis
Migration `supabase/migrations/0005_colis.sql` (tests : `supabase/testing/05_colis_test.sql`).
Pages : `/colis` (envoi, mes colis, réclamations), `/colis/envoyer/[id]`, `/colis/gare` (compagnie et chauffeur : réception, remise), `/suivi` (public, sans compte). Réclamations traitées dans `/admin`.
Un colis (30 kg max) voyage dans un départ Autocar réel : paiement Wallet, valeur déclarée, code de retrait à 6 chiffres, commission compagnie 12 %.

## Lot 6 — Fret
Migration `supabase/migrations/0006_fret.sql` (tests : `supabase/testing/06_fret_test.sql`).
Pages : `/fret` (demande, paiement, mes expéditions, code de livraison), `/fret/chauffeur` (camions, missions, enlèvement avec pesée, livraison par code), `/suivi` (TVC et TVF). Camions approuvés dans `/admin`.
Fret (500 kg et plus) strictement séparé de Colis : tables, tarif, commission (8 %) et suivi propres.

## Lot 7 — Location
Migration `supabase/migrations/0007_location.sql` (tests : `supabase/testing/07_location_test.sql`).
Pages : `/location` (recherche par dates et demande), `/location/mes-locations` (locataire), `/location/loueur` (annonces, demandes, remise, retour). Annonces validées et litiges tranchés dans `/admin`.
Location et caution en séquestre Wallet, remise contre le code du locataire, commission 10 % sur la location (jamais sur la caution). Strictement séparée du Fret. Aucune assurance n'est vendue tant qu'aucun assureur n'est contractualisé.
Droits SQL : dans une nouvelle migration, ne révoquer que les fonctions du lot (jamais `on all functions`).

## Lot 8 — Transports publics
Migration `supabase/migrations/0008_transports_publics.sql` (tests : `supabase/testing/08_transports_test.sql`).
Pages : `/transports` (publique : prochains passages, itinéraire direct ou avec une correspondance, alertes), `/transports/titres`, `/transports/operateur`, `/transports/controle`. Lignes validées dans `/admin` (officielle ou communautaire).
Aucune ligne n'est livrée d'office : les horaires viennent des opérateurs et restent théoriques. Ticket (30 jours, une ligne) et pass (toutes les lignes d'un opérateur) payés par Wallet, contrôlés par un code à 8 chiffres, commission 5 %.

## Lot 9 — Documents
Migration `supabase/migrations/0009_documents.sql` (tests : `supabase/testing/09_documents_test.sql`).
Photos ou PDF (10 Mo) dans un espace de stockage privé, visibles par leur propriétaire et par les modérateurs (admin, fondateur) ; chaque ouverture par l'équipe est journalisée. Aucune identité, aucun rôle et aucun véhicule ne peut être validé sans ses fichiers (`doc_guard`). Lecture par `/documents/[id]` (lien d'une minute).

## Lot 10 — Dates de fin de validité
Migration `supabase/migrations/0010_expirations.sql` (tests : `supabase/testing/10_expirations_test.sql`).
Date obligatoire pour assurances, permis, visite technique, licence et autorisation. Rappel sur le site 30 jours avant ; un document expiré ou refusé bloque les nouvelles activités, sans couper ce qui est déjà engagé. Un document renouvelé est contrôlé dans `/admin`, l'activité continue en attendant.

## Lot 11 — Aide et pages légales
Migration `supabase/migrations/0011_aide.sql` (tests : `supabase/testing/11_aide_test.sql`).
Pages : `/aide` (questions fréquentes, messagerie, ouverte aux visiteurs), `/admin/messages`, `/conditions`, `/confidentialite`, `/mentions-legales`. Les textes légaux sont des PROJETS à faire valider ; à chaque modification, changer `TERMS_VERSION` dans `lib/roles.ts`.

## Lot 12 — Notifications
Migration `supabase/migrations/0012_notifications.sql` (tests : `supabase/testing/12_notifications_test.sql`).
Des déclencheurs créent les notifications à chaque changement d'état (tous les services, dossiers, équipe) ; un échec ne bloque jamais l'opération. Page `/notifications`, compteur dans l'en-tête (`components/NotificationBell.tsx`, vérification toutes les 20 s), alertes de l'appareil tant que le site reste ouvert (`public/sw.js`).
Non construit : alertes quand le site est fermé (Web Push), e-mail, SMS.

## Lot 13 — Sécurité et confiance
Migration `supabase/migrations/0013_securite.sql` (tests : `supabase/testing/13_securite_test.sql`).
Pages : `/securite` (SOS, partage de trajet, contacts), `/trajet/[token]` (lien public), `/signalements`, `/admin/securite`, `/admin/utilisateurs`, `/admin/journal`. Un covoiturage signalé par le passager reste en séquestre jusqu'à la décision de l'équipe. Deux signalements confirmés en 6 mois suspendent le rôle du conducteur.
Non construit : position en direct, SMS automatiques, signalements autocar, fret et transports publics.

## Lot 14 — Billets et compagnie
Migration `supabase/migrations/0014_billets.sql` (tests : `supabase/testing/14_billets_test.sql`).
Un QR code par voyageur (`lib/qr.ts`, sans dépendance), contrôle sur `/autocar/controle`, modification d'un billet, reçus `/wallet/recu/[id]` et relevé mensuel CSV, équipe de la compagnie (gestionnaire, agent de gare), modification et suspension d'un départ, tableau de bord.
Le QR contient l'adresse de la page de contrôle : n'importe quel appareil photo l'ouvre, la lecture dans la page demande un navigateur qui gère `BarcodeDetector`.
Non construit : vente au guichet, notation du voyage, rappels avant départ, blocage temporaire d'un siège.
