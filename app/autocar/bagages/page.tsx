import type { Metadata } from "next";
import Link from "next/link";
import StationNav, { NotStation } from "@/components/StationNav";
import TicketScanner from "@/components/TicketScanner";
import { getTr } from "@/lib/langue";
import { createClient } from "@/lib/supabase/server";
import { loadBag, returnBag } from "../guichet/actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Bagages en soute — Transvia Africa", referrer: "no-referrer" };
type Info = { code: string; state: string; ref: string; names: string | null; origin: string; destination: string; departs_at: string; departure_status: string; loaded_at: string | null; returned_at: string | null };
type Row = { code: string; ref: string; names: string | null; seats: string | null; loaded_at: string | null; returned_at: string | null };
type Dep = { id: string; origin: string; destination: string; departs_at: string; status: string };

export default async function BagsPage({ searchParams }: { searchParams: { c?: string; d?: string; ok?: string; error?: string } }) {
  const { tr, fmtDate } = getTr();
  const supabase = createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const space = (((await supabase.rpc("bus_my_space")).data ?? []) as { id: string }[])[0];
  const code = (searchParams.c ?? "").trim().toUpperCase().slice(0, 20);
  const near = [new Date(Date.now() - 2 * 864e5).toISOString(), new Date(Date.now() + 2 * 864e5).toISOString()];
  const [{ data: found }, { data: list }] = await Promise.all([
    code ? supabase.rpc("bus_bag_info", { p_code: code }) : Promise.resolve({ data: [] }),
    supabase.from("bus_departures").select("id, origin, destination, departs_at, status").or(space ? `company_id.eq.${space.id},driver_id.eq.${user!.id}` : `driver_id.eq.${user!.id}`).neq("status", "annule").gte("departs_at", near[0]).lte("departs_at", near[1]).order("departs_at"),
  ]);
  const g = ((found ?? []) as Info[])[0], deps = (list ?? []) as Dep[];
  if (!space && deps.length === 0 && !g) return <NotStation />;
  const dep = deps.find((x) => x.id === searchParams.d);
  const rows = dep ? (((await supabase.rpc("bus_bag_list", { p_departure: dep.id })).data ?? []) as Row[]) : [];
  const state = (loaded: boolean, returned: boolean) => returned ? tr("Rendu", "Handed back") : loaded ? tr("En soute", "In the hold") : tr("Enregistré, pas encore en soute", "Checked in, not in the hold yet");
  const wide = "w-full rounded px-4 py-3 text-lg font-bold";
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <StationNav title={tr("Bagages en soute", "Bags in the hold")} current="/autocar/bagages" ok={searchParams.ok} error={searchParams.error} />
      {code && !g && <p role="alert" className="rounded bg-red-600 p-4 text-lg font-bold text-white">{tr("Bagage inconnu", "Unknown bag")}<span className="block text-sm font-normal">{tr("Vérifiez que vous êtes connecté avec le bon compte.", "Make sure you are signed in with the right account.")}</span></p>}
      {g && (
        <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <p className={`rounded p-3 text-center text-lg font-extrabold text-white ${g.state === "rendu" ? "bg-navy" : g.state === "a_rendre" ? "bg-green-700" : "bg-navy"}`}>{g.state === "a_rendre" ? tr("À rendre à son propriétaire", "To hand back to its owner") : state(Boolean(g.loaded_at), Boolean(g.returned_at))}</p>
          <p className="text-xl font-bold tracking-wide">{g.code}</p>
          <p>{g.names} · {g.ref}<span className="block text-sm">{g.origin} → {g.destination}, {fmtDate(g.departs_at)}</span></p>
          {g.departure_status === "programme" && !g.loaded_at && !g.returned_at && <form action={loadBag}><input type="hidden" name="code" value={g.code} /><button className={`${wide} bg-green-700 text-white`} type="submit">{tr("Charger en soute", "Load into the hold")}</button></form>}
          {!g.returned_at && g.departure_status !== "en_route" && (
            <form action={returnBag} className="space-y-2"><input type="hidden" name="code" value={g.code} />
              <label className="block text-sm font-semibold">{tr("Référence écrite sur le billet du voyageur", "Reference written on the traveller's ticket")}<input name="proof" required maxLength={200} autoComplete="off" autoCapitalize="characters" placeholder="TVB-…" className="mt-1 block w-full rounded border px-3 py-2 font-normal uppercase" /></label>
              <button className={`${wide} ${g.state === "a_rendre" ? "bg-amber text-navy" : "border"}`} type="submit">{tr("Rendre le bagage", "Hand back the bag")}</button>
              <p className="text-xs text-navy/70">{tr("Demandez toujours le billet : sans la bonne référence, le bagage n'est pas rendu.", "Always ask for the ticket: without the right reference, the bag is not handed back.")}</p>
            </form>
          )}
        </section>
      )}
      <TicketScanner kind="bagage" />
      <form className="flex flex-wrap gap-2 rounded-xl bg-white p-4 text-sm shadow-sm"><input name="c" required maxLength={20} autoComplete="off" autoCapitalize="characters" aria-label={tr("Code du bagage", "Bag code")} placeholder="TVG-…" className="min-w-0 flex-1 basis-52 rounded border px-3 py-2 uppercase" /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Chercher", "Search")}</button></form>
      {deps.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Liste par départ", "List by departure")}</h2>
          <form className="flex flex-wrap gap-2"><select name="d" defaultValue={dep?.id} aria-label={tr("Départ", "Departure")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2">{deps.map((x) => <option key={x.id} value={x.id}>{x.origin} → {x.destination}, {fmtDate(x.departs_at)}</option>)}</select><button className="rounded border px-3 py-2 font-bold" type="submit">{tr("Voir", "View")}</button></form>
          {dep && <p className="font-semibold">{rows.length} {tr("bagage(s)", "bag(s)")} · {rows.filter((r) => r.loaded_at).length} {tr("chargé(s)", "loaded")} · {rows.filter((r) => r.returned_at).length} {tr("rendu(s)", "handed back")}</p>}
          {rows.map((r) => <p key={r.code} className="flex flex-wrap justify-between gap-2 border-t pt-2"><span><Link href={`/autocar/bagages?c=${r.code}&d=${dep!.id}`} className="font-bold underline">{r.code}</Link> · {r.names} ({r.seats})</span><span>{state(Boolean(r.loaded_at), Boolean(r.returned_at))}</span></p>)}
        </section>
      )}
    </div>
  );
}
