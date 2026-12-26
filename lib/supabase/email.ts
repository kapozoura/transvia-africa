import { createClient } from "@supabase/supabase-js";

// Client réservé aux envois d'e-mails (inscription, mot de passe oublié). Le mode « implicit » produit un lien
// utilisable sur n'importe quel appareil ; le mode par défaut du site (PKCE) exige le navigateur de la demande,
// ce qui échoue quand le lien s'ouvre depuis une appli de messagerie.
export const createEmailClient = () =>
  createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, {
    auth: { flowType: "implicit", persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
