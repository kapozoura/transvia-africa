import { SERVICE_LABELS } from "@/lib/pilotage";
import { fcfa, fmtDay } from "@/lib/roles";
import { SERVICES } from "@/lib/services";

export type Offer = { code: string; name: string; percent: number | null; amount: number | null; max: number; min: number; services: string[]; first_only: boolean; ends_on: string };
// « 20 % de réduction, 1 000 FCFA au plus · VTC, Autocar · dès 5 000 FCFA · premier achat · jusqu'au … »
export function offerText(o: Omit<Offer, "code" | "name">, en = false) {
  const tr = (fr: string, e: string) => (en ? e : fr);
  const name = (s: string) => (en ? SERVICES.find((x) => x.key === s)?.en : null) ?? SERVICE_LABELS[s];
  return [o.percent ? tr(`${o.percent} % de réduction, ${fcfa(o.max)} au plus`, `${o.percent}% off, ${fcfa(o.max)} at most`) : tr(`${fcfa(o.amount)} de réduction`, `${fcfa(o.amount)} off`),
    o.services.length === Object.keys(SERVICE_LABELS).length ? tr("tous les services", "all services") : o.services.map(name).join(", "),
    o.min > 0 ? tr(`dès ${fcfa(o.min)} d'achat`, `from ${fcfa(o.min)} spent`) : "", o.first_only ? tr("premier achat seulement", "first purchase only") : "", `${tr("jusqu'au", "until")} ${fmtDay(o.ends_on)}`].filter(Boolean).join(" · ");
}
