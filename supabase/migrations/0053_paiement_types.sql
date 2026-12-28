-- Lot 51 — Types de mouvements du Wallet pour les vrais paiements. À part : une valeur nouvelle ne sert qu'une fois enregistrée.
alter type public.wallet_entry_kind add value if not exists 'recharge';
alter type public.wallet_entry_kind add value if not exists 'retrait';
alter type public.wallet_entry_kind add value if not exists 'retrait_simule';
