import { SERVICE_LABELS } from "@/lib/pilotage";
import { fcfa, fmtDay } from "@/lib/roles";
import { SERVICES } from "@/lib/services";

export type Offer = { code: string; name: string; percent: number | null; amount: number | null; max: number; min: number; services: string[]; first_only: boolean; ends_on: string };
// « 20 % de réduction, 1 000 FCFA au plus · VTC, Autocar · dès 5 000 FCFA · premier achat · jusqu'au … »
export function offerText(o: Omit<Offer, "code" | "name">, tr: (fr: string, en: string) => string = (fr) => fr) {
  const name = (s: string) => tr(SERVICE_LABELS[s], SERVICES.find((x) => x.key === s)?.en ?? SERVICE_LABELS[s]);
  return [o.percent ? `${o.percent} % ${tr("de réduction", "off")}, ${fcfa(o.max)} ${tr("au plus", "at most")}` : `${fcfa(o.amount)} ${tr("de réduction", "off")}`,
    o.services.length === Object.keys(SERVICE_LABELS).length ? tr("tous les services", "all services") : o.services.map(name).join(", "),
    o.min > 0 ? `${tr("achat minimum :", "minimum purchase:")} ${fcfa(o.min)}` : "", o.first_only ? tr("premier achat seulement", "first purchase only") : "", `${tr("jusqu'au", "until")} ${fmtDay(o.ends_on)}`].filter(Boolean).join(" · ");
}
