import { driverLevel as level } from "@/lib/carpool";
import { fmtSlot as slot } from "@/lib/colis";
import { toEnAll } from "@/lib/en-pro";
import { starsText as stars } from "@/lib/fret";
import { getLang, getT, when, wordOf } from "@/lib/i18n";
import { LOCALES } from "@/lib/langs";
import { noticeBody, noticeTitle } from "@/lib/notices";
import * as R from "@/lib/roles";

// Outils de langue des pages. tr("Payer", "Pay") : texte écrit dans la page ; tx(…) : libellé ou message venu d'ailleurs. fr : vrai en français.
export function getTr() {
  const lang = getLang(), fr = lang === "fr", w = wordOf(lang), tr = getT(lang);
  const day = (d: string) => new Date(`${d.slice(0, 10)}T00:00:00Z`).toLocaleDateString(LOCALES[lang], { timeZone: "UTC", day: "numeric", month: "short", year: "numeric" });
  return {
    lang, fr, tr,
    // En arabe, un montant reste groupé et se lit dans le bon sens au milieu de la phrase.
    fcfa: (n: number | string | null | undefined) => (lang === "ar" ? `\u2066${R.fcfa(n as number)}\u2069` : R.fcfa(n as number)),
    tx: <T extends string | undefined | null>(text: T) => (!fr && text ? toEnAll(text, w) : text) as T,
    // Notification ou étape de suivi, écrite en français par la base.
    noteTitle: (text: string) => (fr ? text : noticeTitle(text, w)),
    note: (text: string, title?: string) => (fr ? text : noticeBody(text, w, title)),
    fmtDate: (iso: string) => (fr ? R.fmtDate(iso) : when(iso, lang)),
    fmtDay: (d: string) => (fr ? R.fmtDay(d) : day(d)),
    fmtSlot: (iso: string) => { const h = new Date(iso).getUTCHours(); return fr ? slot(iso) : `${day(iso)}, ${h}:00–${h + 2}:00`; },
    fmtNext: (iso: string) => (fr ? R.fmtNext(iso) : R.fmtNext(iso).replace("maintenant", w("now")).replace("dans ", `${w("in")} `)),
    driverLevel: (t: { driver_verified: boolean; driver_trips: number }) => (fr ? level(t) : t.driver_trips >= 20 && t.driver_verified ? w("Experienced driver") : t.driver_trips >= 5 ? w("Regular driver") : t.driver_trips > 0 ? `${t.driver_trips} ${w("trip(s) completed")}` : w("New driver")),
    starsText: (s: number | null, n: number) => (fr ? stars(s, n) : s ? `${s} ★ (${n})` : w("no review yet")),
  };
}
