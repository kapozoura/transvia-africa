-- Lot 19, deuxième partie : mouvement entre le Wallet d'une entreprise et celui d'un collaborateur. Une valeur d'énumération doit être ajoutée avant d'être utilisée.
alter type public.wallet_entry_kind add value if not exists 'entreprise';
