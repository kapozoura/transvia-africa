import { dayPlus } from "@/lib/roles";

export const SERVICE_LABELS: Record<string, string> = { covoiturage: "Covoiturage", autocar: "Autocar", vtc: "VTC", colis: "Colis", fret: "Fret", location: "Location", transports: "Transports publics" };
export const ENTRY_LABELS: Record<string, string> = { recharge: "Recharge", retrait: "Retrait", recharge_simulee: "Recharge (essai)", retrait_simule: "Retrait (essai)", ajustement_equipe: "Versement ou reprise de l'équipe", paiement: "Paiement d'un client", remboursement: "Remboursement", revenu: "Reversement à un partenaire", commission: "Commission", entreprise: "Entreprise et collaborateur", avantage: "Avantage offert ou repris", credit_entreprise: "Achat d'entreprise à facturer, avoir ou facture payée" };
export const STAFF_LABELS: Record<string, string> = { fondateur: "Fondateur", admin: "Admin", finance: "Finance", croissance: "Croissance" };
export type ServiceRow = { service: string; orders: number; volume_fcfa: number; done: number; cancelled: number; running: number; refunded_fcfa: number; partners_fcfa: number; margin_fcfa: number };
export type DayRow = { day: string; orders: number; volume_fcfa: number; margin_fcfa: number };

const isDay = (d?: string) => Boolean(d && /^20\d\d-\d\d-\d\d$/.test(d) && !Number.isNaN(Date.parse(d)) && new Date(d).toISOString().startsWith(d));
// Période demandée, ou les 30 derniers jours si elle est absente ou impossible (400 jours au plus).
export function period(sp: { du?: string; au?: string }) {
  const from = isDay(sp.du) ? sp.du! : dayPlus(-29);
  const to = isDay(sp.au) ? sp.au! : dayPlus(0);
  const days = (Date.parse(to) - Date.parse(from)) / 864e5;
  return days < 0 || days > 400 ? { from: dayPlus(-29), to: dayPlus(0) } : { from, to };
}
export const sum = <T,>(rows: T[], f: (r: T) => number) => rows.reduce((t, r) => t + Number(f(r)), 0);
