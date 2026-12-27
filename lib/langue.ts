import { driverLevel as level } from "@/lib/carpool";
import { fmtSlot as slot } from "@/lib/colis";
import { toEnAll } from "@/lib/en-pro";
import { starsText as stars } from "@/lib/fret";
import { getLang, when } from "@/lib/i18n";
import * as R from "@/lib/roles";

// Outils de langue des pages de réservation. tr("Payer", "Pay") : texte écrit dans la page ; tx(…) : libellé ou message venu d'ailleurs.
export function getTr() {
  const en = getLang() === "en";
  const day = (d: string) => new Date(`${d.slice(0, 10)}T00:00:00Z`).toLocaleDateString("en-GB", { timeZone: "UTC", day: "numeric", month: "short", year: "numeric" });
  return {
    en,
    tr: (fr: string, e: string) => (en ? e : fr),
    tx: <T extends string | undefined | null>(text: T) => (en && text ? toEnAll(text) : text) as T,
    fmtDate: (iso: string) => (en ? when(iso, "en") : R.fmtDate(iso)),
    fmtDay: (d: string) => (en ? day(d) : R.fmtDay(d)),
    fmtSlot: (iso: string) => { const h = new Date(iso).getUTCHours(); return en ? `${day(iso)}, ${h}:00–${h + 2}:00` : slot(iso); },
    fmtNext: (iso: string) => (en ? R.fmtNext(iso).replace("maintenant", "now").replace("dans ", "in ") : R.fmtNext(iso)),
    driverLevel: (t: { driver_verified: boolean; driver_trips: number }) => (!en ? level(t) : t.driver_trips >= 20 && t.driver_verified ? "Experienced driver" : t.driver_trips >= 5 ? "Regular driver" : t.driver_trips > 0 ? `${t.driver_trips} trip(s) completed` : "New driver"),
    starsText: (s: number | null, n: number) => (en ? (s ? `${s} ★ (${n} reviews)` : "no reviews yet") : stars(s, n)),
  };
}
