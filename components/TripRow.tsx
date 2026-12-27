import Link from "next/link";
import { ServiceBadge } from "@/components/Icon";
import { getLang, getT, onDay, when } from "@/lib/i18n";
import { fcfa } from "@/lib/roles";
import { SERVICES } from "@/lib/services";
import { tripHref, type MyTrip } from "@/lib/voyages";

export default function TripRow({ x }: { x: MyTrip }) {
  const lang = getLang(), t = getT(lang), s = SERVICES.find((k) => k.key === x.service)!;
  const date = x.service === "transports" ? `${t("valable jusqu'au", "valid until")} ${onDay(x.at, lang)}` : ["location", "fret"].includes(x.service) ? onDay(x.at, lang) : when(x.at, lang);
  return (
    <Link href={tripHref(x)} className="flex items-center gap-3 rounded-xl bg-white p-4 shadow-sm">
      <ServiceBadge name={s.key} color={s.color} />
      <span className="min-w-0 flex-1"><span className="block break-words font-bold">{x.route}</span><span className="block text-sm text-navy/70">{lang === "en" ? s.en : s.fr} · {date}</span></span>
      <span className="text-right text-sm"><b className="block whitespace-nowrap">{x.paid_fcfa === 0 && x.service === "fret" ? t("Rien payé", "Nothing paid") : fcfa(x.paid_fcfa)}</b>{x.state === "annule" ? <span className="text-red-700">{t("Annulé", "Cancelled")}</span> : x.state === "termine" ? <span className="text-navy/60">{t("Terminé", "Completed")}</span> : null}{x.refunded_fcfa > 0 && <span className="block text-navy/60">{t("remboursé", "refunded")} {fcfa(x.refunded_fcfa)}</span>}</span>
    </Link>
  );
}
