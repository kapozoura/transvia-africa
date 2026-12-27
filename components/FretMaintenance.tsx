import { addTruckCare, deleteTruckCare, doneTruckCare } from "@/app/fret/actions";
import { VTC_MAINT_LABELS, dayPlus, fcfa, fmtDay } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

type Care = { id: string; truck_id: string; plate: string; kind: string; due_on: string; done_on: string | null; cost_fcfa: number; note: string | null };
export default async function FretMaintenance({ trucks, from }: { trucks: { id: string; plate: string }[]; from: string }) {
  if (trucks.length === 0) return null;
  const list = ((await createClient().rpc("fret_maint_list")).data ?? []) as Care[];
  const today = dayPlus(0), todo = list.filter((m) => !m.done_on), done = list.filter((m) => m.done_on);
  const year = done.filter((m) => m.done_on!.slice(0, 4) === today.slice(0, 4)).reduce((n, m) => n + m.cost_fcfa, 0);
  const field = "rounded border px-2 py-2", back = <input type="hidden" name="from" value={from} />;
  return (
    <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
      <h2 className="text-base font-bold">Entretien des camions{year > 0 ? ` · ${fcfa(year)} cette année` : ""}</h2>
      {todo.length === 0 && <p className="text-navy/70">Aucun entretien prévu. Vous serez prévenu une semaine avant chaque échéance.</p>}
      {todo.map((m) => (
        <div key={m.id} className="space-y-1 border-t pt-2">
          <p><b>{m.plate}</b> · {VTC_MAINT_LABELS[m.kind]} · {m.due_on < today ? <b className="text-red-700">en retard depuis le {fmtDay(m.due_on)}</b> : <>prévu le {fmtDay(m.due_on)}</>}{m.note ? ` · ${m.note}` : ""}</p>
          <div className="flex flex-wrap items-center gap-2">
            <form action={doneTruckCare} className="flex flex-wrap items-center gap-2">{back}<input type="hidden" name="id" value={m.id} /><input name="done" type="date" required max={today} defaultValue={today} aria-label="Fait le" className={field} /><label>Coût <input name="cost" type="number" required min={0} max={100000000} defaultValue={m.cost_fcfa} className={`${field} w-28`} /> FCFA</label><button className="rounded bg-green-600 px-3 py-2 font-bold text-white" type="submit">Effectué</button></form>
            <form action={deleteTruckCare}>{back}<input type="hidden" name="id" value={m.id} /><button className="font-semibold underline" type="submit">Supprimer</button></form>
          </div>
        </div>
      ))}
      <form action={addTruckCare} className="flex flex-wrap items-center gap-2 border-t pt-3">{back}
        <select name="truck" aria-label="Camion" className={field}>{trucks.map((t) => <option key={t.id} value={t.id}>{t.plate}</option>)}</select>
        <select name="kind" aria-label="Type d'entretien" className={field}>{Object.entries(VTC_MAINT_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
        <label>Prévu le <input name="due" type="date" required className={field} /></label>
        <input name="cost" type="number" min={0} max={100000000} aria-label="Coût estimé en FCFA" placeholder="Coût estimé" className={`${field} w-32`} />
        <input name="note" maxLength={200} aria-label="Note" placeholder="Garage, note" className={`${field} min-w-0 flex-1`} />
        <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Programmer</button>
      </form>
      {done.length > 0 && <details><summary className="cursor-pointer font-semibold">Entretiens effectués ({done.length})</summary>{done.map((m) => <p key={m.id} className="border-t py-1">{fmtDay(m.done_on!)} · {m.plate} · {VTC_MAINT_LABELS[m.kind]} · {fcfa(m.cost_fcfa)}{m.note ? ` · ${m.note}` : ""}</p>)}</details>}
    </section>
  );
}
