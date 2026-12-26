import type { Metadata } from "next";
import AutoRefresh from "@/components/AutoRefresh";
import { createClient } from "@/lib/supabase/server";
import { BOOKING_STATUS_LABELS, BUS_BOOKING_LABELS, VTC_STATUS_LABELS, fmtDate } from "@/lib/roles";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Trajet partagé — Transvia Africa", robots: { index: false, follow: false }, referrer: "no-referrer" };

type Shared = { service: string; traveller: string; label: string; departs_at: string; status: string; driver: string | null; vehicle: string | null; delay_min: number | null; updated_at: string };
const LABELS: Record<string, Record<string, string>> = { vtc: VTC_STATUS_LABELS, covoiturage: BOOKING_STATUS_LABELS, autocar: BUS_BOOKING_LABELS };
// Vu par un proche : ni « par vous », ni remboursement.
const CANCELLED = ["annulee_passager", "annulee_conducteur", "annulee_chauffeur", "annule", "annule_compagnie"];

export default async function TrajetPage({ params }: { params: { token: string } }) {
  const { data } = await createClient().rpc("sec_shared", { p_token: params.token });
  const t = ((data ?? []) as Shared[])[0];
  if (!t) return <div className="space-y-2"><h1 className="text-2xl font-extrabold">Trajet partagé</h1><p className="rounded-xl bg-white p-4 shadow-sm">Ce lien n&apos;est plus valable : le partage est terminé ou a été arrêté.</p></div>;
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <AutoRefresh seconds={30} />
      <h1 className="text-2xl font-extrabold">Trajet de {t.traveller || "votre proche"}</h1>
      <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <p className="text-lg font-bold">{t.label}</p>
        <p className="font-semibold text-amber-700">{CANCELLED.includes(t.status) ? "Trajet annulé" : LABELS[t.service]?.[t.status] ?? t.status}</p>
        <p className="text-sm">{t.service === "vtc" ? "Course du" : "Départ prévu"} : {fmtDate(t.departs_at)}{(t.delay_min ?? 0) > 0 ? `, retard annoncé de ${t.delay_min} min` : ""}</p>
        {t.driver && <p className="text-sm">Chauffeur : <b>{t.driver}</b></p>}
        {t.vehicle && <p className="text-sm">Véhicule : <b>{t.vehicle}</b></p>}
        <p className="text-xs text-navy/60">Mis à jour : {fmtDate(t.updated_at)}. Cette page montre les étapes du trajet, pas la position en direct.</p>
      </section>
      <p className="text-sm">Vous êtes inquiet ? Appelez d&apos;abord votre proche. En cas de danger en Côte d&apos;Ivoire : <a href="tel:110" className="font-bold underline">Police 110</a>, <a href="tel:180" className="font-bold underline">Pompiers 180</a>, <a href="tel:185" className="font-bold underline">SAMU 185</a>.</p>
    </div>
  );
}
