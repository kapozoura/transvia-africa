import { SERVICE_LABELS } from "@/lib/pilotage";
import { fcfa, fmtDay } from "@/lib/roles";

export type Offer = { code: string; name: string; percent: number | null; amount: number | null; max: number; min: number; services: string[]; first_only: boolean; ends_on: string };
// « 20 % de réduction, 1 000 FCFA au plus · VTC, Autocar · dès 5 000 FCFA · premier achat · jusqu'au … »
export const offerText = (o: Omit<Offer, "code" | "name">) =>
  [o.percent ? `${o.percent} % de réduction, ${fcfa(o.max)} au plus` : `${fcfa(o.amount)} de réduction`, o.services.length === Object.keys(SERVICE_LABELS).length ? "tous les services" : o.services.map((s) => SERVICE_LABELS[s]).join(", "),
    o.min > 0 ? `dès ${fcfa(o.min)} d'achat` : "", o.first_only ? "premier achat seulement" : "", `jusqu'au ${fmtDay(o.ends_on)}`].filter(Boolean).join(" · ");
