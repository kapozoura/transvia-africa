-- Lot 20 : mouvement offert par Transvia (code promo, points, parrainage). Une valeur d'énumération doit être ajoutée avant d'être utilisée.
alter type public.wallet_entry_kind add value if not exists 'avantage';
