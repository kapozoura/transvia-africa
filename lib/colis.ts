import { fmtDate, fmtDay } from "@/lib/roles";

export const SLOTS = [8, 10, 12, 14, 16, 18];
export const slotText = (h: number) => `${h} h – ${h + 2} h`;
// Les heures d'Abidjan sont en GMT.
export const fmtSlot = (iso: string) => `${fmtDay(iso.slice(0, 10))}, ${slotText(new Date(iso).getUTCHours())}`;
export const PLACE_MODES: Record<string, string> = { gare: "En gare", domicile: "À domicile", relais: "Point relais" };
export const LEG_STATUS: Record<string, string> = {
  attente: "à venir", disponible: "recherche d'un coursier", prise: "coursier trouvé", recupere: "colis chez le coursier", retour: "retour en gare", terminee: "terminé", echouee: "non livré", annulee: "annulé",
};
export const LEG_FAILURES: Record<string, string> = { absent: "Destinataire absent", injoignable: "Destinataire injoignable", adresse: "Adresse introuvable", refus: "Colis refusé" };
export const VEHICLES: Record<string, string> = { moto: "Moto (25 kg)", camionnette: "Camionnette (500 kg)" };
export const RELAY_STATUS: Record<string, string> = { en_validation: "En validation Transvia", publie: "Validé", refuse: "Refusé" };
export const ARRIVAL_LABELS: Record<string, string> = { bon: "Bon état", abime: "Abîmé", manquant: "Manquant" };
export type Relay = { id: string; name: string; zone: string; address: string; hours: string };
export type Leg = {
  id: string; kind: string; mode: string; zone: string; address: string; landmark: string | null; contact_name: string; contact_phone: string; slot_at: string | null; fee_fcfa: number;
  status: string; attempts: number; last_failure: string | null; courier_name: string | null; courier_phone: string | null;
};
export const parcelText = (p: { ref: string; recipient_name: string }, otp: string, origin: string, where: string, place?: string) =>
  `Bonjour ${p.recipient_name}, un colis Transvia vous est envoyé (${p.ref}). ${where} Code de retrait : ${otp}. Ne le donnez qu'au moment de recevoir le colis. Votre QR code et le suivi : ${origin}/retrait#${p.ref}.${otp}${place ? ` Montrez votre porte au coursier sur la carte : ${origin}/lieu/${place}` : ""}`;
export { fmtDate };

// Bornes des créneaux à domicile : null = maintenant. L'arrivée tient compte du retard annoncé et n'est jamais dans le passé.
export const shift = (iso: string | null, hours = 0) => new Date((iso ? Date.parse(iso) : Date.now()) + hours * 3600000).toISOString();
export const arrivalOf = (d: { arrives_at: string; delay_min: number }) => new Date(Math.max(Date.parse(d.arrives_at) + d.delay_min * 60000, Date.now())).toISOString();

// Réclamation : ceux qui ont eu le colis, puis toutes les décisions possibles sur le responsable.
export const CLAIM_PARTIES: Record<string, string> = { compagnie: "Compagnie", coursier: "Coursier", relais: "Point relais" };
export const CLAIM_FAULTS: Record<string, string> = { ...CLAIM_PARTIES, transvia: "Transvia", expediteur: "Expéditeur", aucun: "Personne" };
