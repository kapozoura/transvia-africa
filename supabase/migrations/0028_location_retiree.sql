-- Lot 23 — une annonce de location peut être retirée pour de bon. Une valeur ajoutée à une liste ne s'utilise qu'après sa propre migration.
alter type public.rental_listing_status add value if not exists 'retiree';
