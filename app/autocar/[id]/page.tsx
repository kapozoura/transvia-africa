import Link from "next/link";
import PayBy from "@/components/PayBy";
import { notFound } from "next/navigation";
import SeatMap from "@/components/SeatMap";
import type { BusInfo } from "@/lib/bus";
import { createClient } from "@/lib/supabase/server";
import { fcfa, fmtDate } from "@/lib/roles";
import { bookBus } from "../actions";

export const dynamic = "force-dynamic";

export default async function SeatPage({ params, searchParams }: { params: { id: string }; searchParams: { error?: string } }) {
  const supabase = createClient();
  const { data: info } = await supabase.rpc("bus_departure_info", { p_departure: params.id });
  const dep = ((info ?? []) as BusInfo[])[0];
  if (!dep) notFound();
  const { data: taken } = await supabase.rpc("bus_taken_seats", { p_departure: params.id });

  return (
    <div className="space-y-4">
      <Link href="/autocar" className="text-sm font-semibold underline">← Retour aux départs</Link>
      <h1 className="text-2xl font-extrabold">{dep.origin} → {dep.destination}</h1>
      <p className="text-sm text-navy/70">{fmtDate(dep.departs_at)} · {fcfa(dep.price_fcfa)} par siège · {dep.company}, {dep.vehicle}</p>
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {!dep.on_sale ? (
        <p className="rounded bg-amber/20 p-3 text-sm font-semibold">Ce départ n&apos;est plus réservable.</p>
      ) : (
        <form action={bookBus} className="space-y-4">
          <input type="hidden" name="departure" value={dep.id} />
          <section className="rounded-xl bg-white p-4 shadow-sm">
            <h2 className="mb-2 font-bold">Plan des sièges (4 maximum)</h2>
            <SeatMap seats={dep.seats} taken={(taken ?? []) as number[]} />
          </section>
          <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <h2 className="font-bold">Voyageurs (dans l&apos;ordre des numéros de siège choisis)</h2>
            {[1, 2, 3, 4].map((i) => (
              <div key={i} className="flex gap-2">
                <input name={`name_${i}`} placeholder={`Nom du voyageur ${i}`} className="flex-1 rounded border px-2 py-1" />
                <input name={`phone_${i}`} placeholder="Téléphone" className="w-40 rounded border px-2 py-1" />
              </div>
            ))}
            <label className="block text-sm">Bagages supplémentaires (2 000 FCFA chacun) :{" "}
              <select name="baggage" className="rounded border px-2 py-1">{[0, 1, 2, 3, 4].map((n) => <option key={n}>{n}</option>)}</select>
            </label>
          </section>
<PayBy service="autocar" />
          <button className="rounded bg-amber px-5 py-2 font-bold text-navy" type="submit">Payer et réserver</button>
        </form>
      )}
    </div>
  );
}
