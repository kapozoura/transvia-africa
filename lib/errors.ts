// Traduit une erreur Supabase en message français. Nos fonctions SQL écrivent déjà un message clair
// (code P0001) : on le garde. Tout le reste (contraintes, session, réseau) ne doit jamais s'afficher brut.
const BY_CODE: Record<string, string> = {
  "22P02": "Une valeur du formulaire est invalide : vérifiez les champs.",
  "22007": "Date ou heure invalide.",
  "22008": "Date ou heure invalide.",
  "22003": "Un montant ou un nombre est trop grand.",
  "23502": "Un champ obligatoire est vide.",
  "23503": "Un élément choisi n'existe plus : rechargez la page.",
  "23505": "Cet élément est déjà enregistré.",
  "23514": "Une valeur est hors des limites autorisées : vérifiez les champs.",
  "42501": "Action non autorisée.",
  PGRST301: "Session expirée : reconnectez-vous.",
  user_already_exists: "Un compte existe déjà avec cet e-mail : connectez-vous.",
  email_exists: "Un compte existe déjà avec cet e-mail : connectez-vous.",
  email_address_invalid: "Adresse e-mail invalide.",
  validation_failed: "Adresse e-mail ou mot de passe invalide.",
  weak_password: "Mot de passe trop simple : choisissez-en un plus long et moins courant.",
  same_password: "Le nouveau mot de passe doit être différent de l'ancien.",
  over_email_send_rate_limit: "Trop d'e-mails envoyés : réessayez dans une heure.",
  over_request_rate_limit: "Trop de tentatives : réessayez dans quelques minutes.",
  session_not_found: "Session expirée : reconnectez-vous.",
  email_not_confirmed: "Confirmez d'abord votre e-mail : le lien est dans votre boîte de réception.",
};

export function frError(error: { message: string; code?: string | null }): string {
  const code = error.code ?? "";
  if (code === "P0001") return error.message.replace(/\d{4,}(?= (?:FCFA|kg|km)\b)/g, (n) => new Intl.NumberFormat("fr-FR").format(Number(n)));
  if (error.message.includes("wallets_balance_fcfa_check")) return "Solde Wallet insuffisant.";
  if (BY_CODE[code]) return BY_CODE[code];
  console.error("Erreur non traduite", code, error.message);
  return "Un problème technique est survenu : réessayez dans un instant.";
}

// Redirection interne seulement : « //site » et « /\site » mèneraient hors de Transvia.
export const safeNext = (next: string | null | undefined, fallback = "/compte") =>
  next && /^\/(?![/\\])/.test(next) ? next : fallback;
