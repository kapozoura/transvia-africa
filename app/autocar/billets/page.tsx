import { getTr } from "@/lib/langue";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import type { BusBooking } from "@/lib/bus";
import { BUS_BOOKING_LABELS } from "@/lib/roles";
import { cancelBusBooking } from "../actions";

export const dynamic = "force-dynamic";

export default async function BilletsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const { data, error } = await createClient().rpc("bus_my_bookings");
  const list = (data ?? []) as BusBooking[];
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-x-4">
        <h1 className="text-2xl font-extrabold">{tr("Mes billets Autocar", "My coach tickets")}</h1>
        <Link href="/autocar" className="text-sm font-semibold underline">{tr("Chercher un départ", "Find a departure")}</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tr("Vos billets n'ont pas pu être chargés : réessayez dans un instant.", "Your tickets could not be loaded: try again in a moment.")}</p>}
      {!error && list.length === 0 && <p className="text-sm text-navy/70">{tr("Aucun billet.", "No ticket yet.")}</p>}
      {list.map((b) => (
        <section key={b.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <p className="font-bold">{b.origin} → {b.destination} <span className="text-sm font-normal">· {b.company}</span></p>
            <span className="rounded bg-navy px-2 py-1 text-xs font-bold text-white">{b.ref}</span>
          </div>
          <p className="text-sm text-navy/70">{fmtDate(b.departs_at)}{b.delay_min > 0 ? ` ${tr("· retard annoncé +", "· delay announced +")}${b.delay_min} min` : ""}</p>
          <p className="text-xs font-bold">{tx(BUS_BOOKING_LABELS[b.status])} · {fcfa(b.total_fcfa)}{b.refunded_fcfa > 0 ? ` ${tr("· remboursé", "· refunded")} ${fcfa(b.refunded_fcfa)}` : ""}</p>
          {b.free_cancel && b.refund_now !== null && <p className="rounded bg-amber/20 p-2 text-sm font-semibold">{tr("La compagnie a changé l'horaire. Vous pouvez annuler et être remboursé à 100 %.", "The company changed the time. You can cancel and get a 100% refund.")}</p>}
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2 text-sm font-semibold">
            <Link href={`/autocar/billets/${b.id}`} className={["confirme", "embarque"].includes(b.status) ? "rounded bg-amber px-4 py-2 font-bold text-navy" : "underline"}>{["confirme", "embarque"].includes(b.status) ? tr("Voir le billet et le QR code", "See the ticket and QR code") : tr("Voir le reçu", "See the receipt")}</Link>
            {b.change_fee !== null && <Link href={`/autocar/billets/${b.id}/modifier`} className="underline">{tr("Modifier", "Change")}</Link>}
            {b.status === "arrive" && Date.parse(b.arrives_at) > Date.now() - 30 * 86400000 && <Link href={`/autocar/billets/${b.id}#note`} className="underline">{tr("Noter ce voyage", "Rate this trip")}</Link>}
            {["confirme", "embarque"].includes(b.status) && <Link href="/securite" className="underline">{tr("Partager mon trajet", "Share my trip")}</Link>}
          </div>
          {b.refund_now !== null && (
            <details className="text-sm">
              <summary className="cursor-pointer font-semibold text-red-700">{tr("Annuler ce billet", "Cancel this ticket")}</summary>
              <form action={cancelBusBooking} className="mt-2 space-y-2 rounded bg-red-50 p-3">
                <input type="hidden" name="booking" value={b.id} />
                <p>{tr("Si vous annulez maintenant, vous récupérez", "If you cancel now, you get back")} <b>{fcfa(b.refund_now)}</b> {tr("sur", "out of")} {fcfa(b.total_fcfa)}.</p>
                <button className="rounded bg-red-600 px-3 py-2 font-bold text-white" type="submit">{tr("Confirmer l'annulation", "Confirm cancellation")}</button>
              </form>
            </details>
          )}
        </section>
      ))}
    </div>
  );
}
