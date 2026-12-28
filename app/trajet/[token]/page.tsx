import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import RideLive from "@/components/RideLive";
import AutoRefresh from "@/components/AutoRefresh";
import { EMERGENCY_LABELS, getPlaces } from "@/lib/pays";
import { createClient } from "@/lib/supabase/server";
import { BOOKING_STATUS_LABELS, BUS_BOOKING_LABELS, VTC_STATUS_LABELS } from "@/lib/roles";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Trajet partagé — Transvia Africa", robots: { index: false, follow: false }, referrer: "no-referrer" };

type Shared = { service: string; traveller: string; label: string; departs_at: string; status: string; driver: string | null; vehicle: string | null; delay_min: number | null; updated_at: string };
const LABELS: Record<string, Record<string, string>> = { vtc: VTC_STATUS_LABELS, covoiturage: BOOKING_STATUS_LABELS, autocar: BUS_BOOKING_LABELS };
// Vu par un proche : ni « par vous », ni remboursement.
const CANCELLED = ["annulee_passager", "annulee_conducteur", "annulee_chauffeur", "annule", "annule_compagnie"];

export default async function TrajetPage({ params }: { params: { token: string } }) {
  const { tr, tx, fmtDate } = getTr();
  const { data } = await createClient().rpc("sec_shared", { p_token: params.token });
  const places = await getPlaces();
  const t = ((data ?? []) as Shared[])[0];
  if (!t) return <div className="space-y-2"><h1 className="text-2xl font-extrabold">{tr("Trajet partagé", "Shared trip")}</h1><p className="rounded-xl bg-white p-4 shadow-sm">{tr("Ce lien n'est plus valable : le partage est terminé ou a été arrêté.", "This link is no longer valid: sharing has ended or was stopped.")}</p></div>;
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <AutoRefresh seconds={30} />
      <h1 className="text-2xl font-extrabold">{tr("Trajet de", "Trip of")} {t.traveller || tr("votre proche", "your friend or relative")}</h1>
      <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <p className="text-lg font-bold">{t.label}</p>
        <p className="font-semibold text-amber-700">{CANCELLED.includes(t.status) ? tr("Trajet annulé", "Trip cancelled") : tx(LABELS[t.service]?.[t.status] ?? t.status)}</p>
        <p className="text-sm">{t.service === "vtc" ? tr("Course du", "Ride on") : tr("Départ prévu", "Planned departure")} : {fmtDate(t.departs_at)}{(t.delay_min ?? 0) > 0 ? `${tr(", retard annoncé de", ", delay announced:")} ${t.delay_min} min` : ""}</p>
        {t.driver && <p className="text-sm">{tr("Chauffeur :", "Driver:")} <b>{t.driver}</b></p>}
        {t.vehicle && <p className="text-sm">{tr("Véhicule :", "Vehicle:")} <b>{t.vehicle}</b></p>}
        {t.service === "vtc" && t.status === "en_cours" && <RideLive token={params.token} stage="route" />}
        {t.service === "autocar" && t.status === "embarque" && <RideLive kind="autocar" token={params.token} stage="route" />}
        {t.service === "covoiturage" && t.status === "confirmee" && <RideLive kind="covoiturage" token={params.token} stage="route" />}
        <p className="text-xs text-navy/70">{tr("Mis à jour :", "Updated:")} {fmtDate(t.updated_at)}{t.service === "vtc" ? tr(". La carte apparaît pendant la course si le chauffeur montre sa position.", ". The map appears during the ride if the driver shows their position.") : t.service === "autocar" ? tr(". La carte apparaît pendant le voyage si le chauffeur montre la position de l'autocar.", ". The map appears during the trip if the driver shows the coach's position.") : tr(". La carte apparaît quand votre proche est à bord, si le conducteur montre sa position.", ". The map appears once your relative is on board, if the driver shows their position.")}</p>
      </section>
      <p className="text-sm">{tr("Vous êtes inquiet ? Appelez d'abord votre proche. En cas de danger :", "Worried? Call your friend or relative first. In case of danger:")}</p>
      {places.map((p) => <p key={p.code} className="text-sm">{places.length > 1 && <b>{tx(p.country)} : </b>}{Object.keys(EMERGENCY_LABELS).filter((k) => p.numbers[k]).map((k, i) => <span key={k}>{i > 0 ? ", " : ""}<a href={`tel:${p.numbers[k]}`} className="font-bold underline">{tx(EMERGENCY_LABELS[k])} {p.numbers[k]}</a></span>)}</p>)}
    </div>
  );
}
