import { getTr } from "@/lib/langue";
import { createClient } from "@/lib/supabase/server";
import { COLIS_STATUS_LABELS, FRET_STATUS_LABELS } from "@/lib/roles";

export const dynamic = "force-dynamic";

type Row = { ref: string; status: string; origin: string; destination: string; departs_at?: string; pickup_date?: string; delay_min?: number; event_status: string; event_note: string; event_at: string };

export default async function SuiviPage({ searchParams }: { searchParams: { ref?: string } }) {
  const { note, tr, tx, fmtDate, fmtDay } = getTr();
  const ref = (searchParams.ref ?? "").trim();
  const isFret = ref.toUpperCase().startsWith("TVF");
  const rows = ref ? (((await createClient().rpc(isFret ? "fret_track" : "colis_track", { p_ref: ref })).data ?? []) as Row[]) : [];
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <h1 className="text-2xl font-extrabold">{tr("Suivre un colis ou un fret", "Track a parcel or a shipment")}</h1>
      <form className="flex flex-wrap gap-2">
        <input name="ref" aria-label={tr("Code de suivi", "Tracking code")} defaultValue={ref} placeholder={tr("Code de suivi (TVC-… colis, TVF-… fret)", "Tracking code (TVC-… parcel, TVF-… freight)")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
        <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Suivre", "Track")}</button>
      </form>
      {ref && rows.length === 0 && <p className="rounded bg-amber/20 p-3 text-sm font-semibold">{tr("Code introuvable.", "Code not found.")}</p>}
      {rows.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <p className="font-bold">{rows[0].origin} → {rows[0].destination} · {isFret ? `${tr("enlèvement le", "pick-up on")} ${fmtDay(rows[0].pickup_date as string)}` : `${tr("départ", "departure")} ${fmtDate(rows[0].departs_at as string)}`}</p>
          {!isFret && (rows[0].delay_min ?? 0) > 0 && <p className="text-sm font-bold text-red-700">{tr("Retard annoncé : +", "Delay announced: +")}{rows[0].delay_min} min</p>}
          <p className="text-sm font-bold text-amber-700">{tx((isFret ? FRET_STATUS_LABELS : COLIS_STATUS_LABELS)[rows[0].status])}</p>
          <ol className="space-y-1 border-s-2 border-amber ps-3 text-sm">
            {rows.map((r, i) => <li key={i}><b>{fmtDate(r.event_at)}</b> — {note(r.event_note)}</li>)}
          </ol>
          <p className="text-xs text-navy/70">{tr("La remise se fait contre le code fourni à l'expéditeur.", "Handed over against the code given to the sender.")}</p>
        </section>
      )}
    </div>
  );
}
