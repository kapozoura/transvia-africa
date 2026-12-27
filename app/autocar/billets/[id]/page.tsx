import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import KeepOffline from "@/components/KeepOffline";
import PrintButton from "@/components/PrintButton";
import QrCode from "@/components/QrCode";
import { siteOrigin, type BusBooking, type BusTicket } from "@/lib/bus";
import { createClient } from "@/lib/supabase/server";
import { BUS_BOOKING_LABELS, fcfa, fmtDate } from "@/lib/roles";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Billet Autocar — Transvia Africa" };

export default async function BilletPage({ params, searchParams }: { params: { id: string }; searchParams: { ok?: string } }) {
  const supabase = createClient();
  const { data } = await supabase.rpc("bus_my_bookings");
  const b = ((data ?? []) as BusBooking[]).find((x) => x.id === params.id);
  if (!b) notFound();
  const { data: rows } = await supabase.rpc("bus_tickets", { p_booking: b.id });
  const tickets = (rows ?? []) as BusTicket[];
  const usable = ["confirme", "embarque"].includes(b.status);
  const origin = siteOrigin();
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2 print:hidden">
        <Link href="/autocar/billets" className="text-sm font-semibold underline">Mes billets</Link>
        <PrintButton label={usable ? "Imprimer ou enregistrer en PDF" : "Imprimer le reçu"} />
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700 print:hidden">{searchParams.ok}</p>}
      {usable && <KeepOffline title={`Autocar ${b.origin} → ${b.destination}, ${fmtDate(b.departs_at)}`} />}
      <section className="space-y-1 rounded-xl bg-white p-4 shadow-sm">
        <h1 className="text-2xl font-extrabold">{b.origin} → {b.destination}</h1>
        <p className="font-semibold">{fmtDate(b.departs_at)}{b.delay_min > 0 ? ` (retard annoncé +${b.delay_min} min)` : ""}</p>
        <p className="text-sm">Arrivée prévue : {fmtDate(b.arrives_at)}. Heure d&apos;Abidjan.</p>
        <p className="text-sm">{b.company}{b.phone ? ` · ${b.phone}` : ""}{b.address ? ` · ${b.address}` : ""}</p>
        <p className="text-sm">Autocar {b.vehicle}, {b.plate} · Référence <b>{b.ref}</b> · <b>{BUS_BOOKING_LABELS[b.status]}</b></p>
      </section>
      {usable && (
        <div className="grid gap-4 sm:grid-cols-2">
          {tickets.map((t) => (
            <section key={t.code} className="flex flex-col items-center gap-2 rounded-xl bg-white p-4 text-center shadow-sm [break-inside:avoid]">
              <p className="text-lg font-extrabold">Siège {t.seat_no}</p>
              <p className="font-semibold">{t.passenger_name}</p>
              {t.boarded_at ? <p className="rounded bg-green-50 p-4 font-bold text-green-700">Embarqué le {fmtDate(t.boarded_at)}</p> : <QrCode text={`${origin}/autocar/controle?b=${t.code}`} label={`QR code du billet de ${t.passenger_name}, siège ${t.seat_no}`} />}
            </section>
          ))}
        </div>
      )}
      {usable && <p className="text-sm text-navy/70 print:hidden">Montrez un QR code par voyageur à l&apos;embarquement, ouvert 2 h avant le départ. Ne le partagez pas : la première personne qui le présente embarque.</p>}
      <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="font-bold">Reçu</h2>
        <dl className="mt-1 divide-y">
          <div className="flex justify-between py-1"><dt>Acheté le</dt><dd>{fmtDate(b.created_at)}</dd></div>
          <div className="flex justify-between py-1"><dt>Voyageurs</dt><dd>{tickets.length || "—"}</dd></div>
          <div className="flex justify-between py-1"><dt>Bagages supplémentaires</dt><dd>{b.baggage_extra}</dd></div>
          {b.fees_fcfa > 0 && <div className="flex justify-between py-1"><dt>Dont frais de modification</dt><dd>{fcfa(b.fees_fcfa)}</dd></div>}
          <div className="flex justify-between py-1 font-bold"><dt>Payé avec le Wallet</dt><dd>{fcfa(b.total_fcfa)}</dd></div>
          {b.refunded_fcfa > 0 && <div className="flex justify-between py-1 font-bold"><dt>Remboursé</dt><dd>{fcfa(b.refunded_fcfa)}</dd></div>}
        </dl>
        <p className="mt-2 text-xs text-navy/60">Version de test : aucun paiement réel. Ce reçu n&apos;est pas une facture fiscale.</p>
      </section>
    </div>
  );
}
