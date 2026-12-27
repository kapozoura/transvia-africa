import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import { notFound } from "next/navigation";
import PrintButton from "@/components/PrintButton";
import QrCode from "@/components/QrCode";
import { siteOrigin } from "@/lib/bus";
import { createClient } from "@/lib/supabase/server";
import { COLIS_SERVICE_LABELS, COLIS_SIZE_LABELS } from "@/lib/roles";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Étiquette de colis — Transvia Africa" };

export default async function LabelPage({ params }: { params: { id: string } }) {
  const { tr, tx, fmtDate } = getTr();
  const supabase = createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const { data: p } = await supabase.from("colis_parcels").select("ref, recipient_name, weight_kg, size, service, bus_departures(origin, destination, departs_at)").eq("id", params.id).eq("sender_id", user!.id).maybeSingle();
  if (!p) notFound();
  const d = (Array.isArray(p.bus_departures) ? p.bus_departures[0] : p.bus_departures) as { origin: string; destination: string; departs_at: string } | null;
  return (
    <div className="mx-auto max-w-sm space-y-3">
      <section className="space-y-2 rounded-xl border-2 border-navy bg-white p-4 text-center">
        <p className="font-extrabold">TRANSVIA AFRICA</p>
        <p className="text-2xl font-extrabold">{d?.origin} → {d?.destination}</p>
        <div className="flex justify-center"><QrCode text={`${siteOrigin()}/colis/scan?c=${p.ref}`} label={`${tr("Étiquette du colis", "Parcel label")} ${p.ref}`} /></div>
        <p className="text-2xl font-extrabold tracking-widest">{p.ref}</p>
        <p className="font-bold">{tr("Pour", "For")} {p.recipient_name}</p>
        <p className="text-sm">{d ? fmtDate(d.departs_at) : ""} · {p.weight_kg} kg · {tx(COLIS_SIZE_LABELS[p.size])} · {tx(COLIS_SERVICE_LABELS[p.service])}</p>
      </section>
      <PrintButton label={tr("Imprimer l'étiquette", "Print the label")} />
      <p className="text-sm text-navy/70 print:hidden">{tr("Pas d'imprimante ? Écrivez le code", "No printer? Write the code")} {p.ref} {tr("en grand sur le colis. N'écrivez jamais le code de retrait dessus.", "in large letters on the parcel. Never write the pick-up code on it.")}</p>
    </div>
  );
}
