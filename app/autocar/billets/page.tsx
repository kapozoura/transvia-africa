import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import type { BusBooking } from "@/lib/bus";
import { BUS_BOOKING_LABELS, fcfa, fmtDate } from "@/lib/roles";
import { cancelBusBooking } from "../actions";

export const dynamic = "force-dynamic";

export default async function BilletsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { data, error } = await createClient().rpc("bus_my_bookings");
  const list = (data ?? []) as BusBooking[];
  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <h1 className="text-2xl font-extrabold">Mes billets Autocar</h1>
        <Link href="/autocar" className="text-sm font-semibold underline">Chercher un départ</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">Vos billets n&apos;ont pas pu être chargés : réessayez dans un instant.</p>}
      {!error && list.length === 0 && <p className="text-sm text-navy/60">Aucun billet.</p>}
      {list.map((b) => (
        <section key={b.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p className="font-bold">{b.origin} → {b.destination} <span className="text-sm font-normal">· {b.company}</span></p>
            <span className="rounded bg-navy px-2 py-1 text-xs font-bold text-white">{b.ref}</span>
          </div>
          <p className="text-sm text-navy/70">{fmtDate(b.departs_at)}{b.delay_min > 0 ? ` · retard annoncé +${b.delay_min} min` : ""}</p>
          <p className="text-xs font-bold">{BUS_BOOKING_LABELS[b.status]} · {fcfa(b.total_fcfa)}{b.refunded_fcfa > 0 ? ` · remboursé ${fcfa(b.refunded_fcfa)}` : ""}</p>
          {b.free_cancel && b.refund_now !== null && <p className="rounded bg-amber/20 p-2 text-sm font-semibold">La compagnie a changé l&apos;horaire. Vous pouvez annuler et être remboursé à 100 %.</p>}
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2 text-sm font-semibold">
            <Link href={`/autocar/billets/${b.id}`} className={["confirme", "embarque"].includes(b.status) ? "rounded bg-amber px-4 py-2 font-bold text-navy" : "underline"}>{["confirme", "embarque"].includes(b.status) ? "Voir le billet et le QR code" : "Voir le reçu"}</Link>
            {b.change_fee !== null && <Link href={`/autocar/billets/${b.id}/modifier`} className="underline">Modifier</Link>}
            {["confirme", "embarque"].includes(b.status) && <Link href="/securite" className="underline">Partager mon trajet</Link>}
          </div>
          {b.refund_now !== null && (
            <details className="text-sm">
              <summary className="cursor-pointer font-semibold text-red-700">Annuler ce billet</summary>
              <form action={cancelBusBooking} className="mt-2 space-y-2 rounded bg-red-50 p-3">
                <input type="hidden" name="booking" value={b.id} />
                <p>Si vous annulez maintenant, vous récupérez <b>{fcfa(b.refund_now)}</b> sur {fcfa(b.total_fcfa)}.</p>
                <button className="rounded bg-red-600 px-3 py-2 font-bold text-white" type="submit">Confirmer l&apos;annulation</button>
              </form>
            </details>
          )}
        </section>
      ))}
    </div>
  );
}
