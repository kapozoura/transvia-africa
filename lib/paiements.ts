type Two = [string, string];
export const OPERATORS: Record<string, string> = { wave: "Wave", orange: "Orange Money", mtn: "MTN MoMo" };
export type PayStatus = "a_creer" | "attente" | "expire" | "a_valider" | "a_envoyer" | "envoi" | "reussi" | "echoue" | "annule" | "ecart";
export type PayOrder = { id: string; ref: string; kind: "recharge" | "retrait"; operator: string; amount_fcfa: number; phone: string; live: boolean; status: PayStatus; url: string | null; reason: string | null; created_at: string; done_at: string | null };

export const PAY_STATUS: Record<PayStatus, Two> = {
  a_creer: ["Préparation", "Getting ready"], attente: ["En attente de votre accord", "Waiting for your approval"], expire: ["Expiré", "Expired"], a_valider: ["En cours de validation", "Being approved"],
  a_envoyer: ["Envoi en préparation", "Transfer being prepared"], envoi: ["Envoi en cours", "Transfer under way"], reussi: ["Réussi", "Done"], echoue: ["Échoué", "Failed"], annule: ["Annulé", "Cancelled"], ecart: ["En vérification par Transvia", "Being checked by Transvia"],
};
export const payOpen = (s: PayStatus) => ["a_creer", "attente", "a_envoyer", "envoi"].includes(s);
export const payTone = (s: PayStatus) => (s === "reussi" ? "text-green-700" : s === "echoue" || s === "annule" || s === "expire" ? "text-red-700" : "text-navy");
