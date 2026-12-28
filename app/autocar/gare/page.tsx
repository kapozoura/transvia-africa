import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { addFound, answerLostBus, returnLostBus, setQuay } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Quais et objets trouvés — Transvia Africa" };
type Item = { id: string; description: string; status: string; answer: string | null; shelf: string | null; returned_to: string | null; created_at: string; passenger: string | null; phone: string | null; route: string | null; departs_at: string | null; seats: string | null };
type Dep = { id: string; origin: string; destination: string; departs_at: string; status: string; delay_min: number; plate: string };

export default async function StationPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDate } = getTr();
  const supabase = createClient();
  const { data: spaces } = await supabase.rpc("bus_my_space");
  const space = ((spaces ?? []) as { id: string; name: string }[])[0];
  if (!space) return <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Cette page est pour l'équipe d'une compagnie.", "This page is for the team of a coach company.")} <Link href="/autocar" className="underline">{tr("Retour aux autocars", "Back to coaches")}</Link></p>;
  const [{ data: d }, { data: l }] = await Promise.all([supabase.rpc("bus_company_departures"), supabase.rpc("bus_lost_company")]);
  const deps = ((d ?? []) as Dep[]).filter((x) => x.status === "programme" && Date.parse(x.departs_at) < Date.now() + 48 * 3600000);
  const { data: q } = await supabase.from("bus_departures").select("id, quay").in("id", deps.map((x) => x.id));
  const quay = new Map((q ?? []).map((x) => [x.id as string, x.quay as string | null]));
  const items = (l ?? []) as Item[];
  const live = items.filter((i) => ["declare", "retrouve"].includes(i.status)), past = items.filter((i) => !live.includes(i));
  const input = "rounded border px-2 py-2", navy = "rounded bg-navy px-3 py-2 font-bold text-white";
  const who = (i: Item) => (i.passenger ? `${i.passenger} · ${i.route}, ${fmtDate(i.departs_at!)}${i.seats ? `${tr(", siège", ", seat")} ${i.seats}` : ""}` : tr("Propriétaire inconnu", "Unknown owner"));
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{tr("Quais et objets trouvés", "Platforms and lost property")}</h1><div className="flex gap-3 text-sm font-semibold"><Link href="/autocar/compagnie" className="underline">{space.name}</Link><Link href="/autocar/guichet" className="underline">{tr("Guichet", "Ticket desk")}</Link><Link href="/colis/gare" className="underline">{tr("Colis en gare", "Parcels at the station")}</Link></div></div>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">{tr("Quais des prochaines 48 heures", "Platforms for the next 48 hours")}</h2>
        <p className="text-navy/70">{tr("Les voyageurs sont prévenus dès que vous indiquez ou changez un quai.", "Passengers are notified as soon as you enter or change a platform.")}</p>
        {deps.length === 0 && <p>{tr("Aucun départ dans les 48 heures.", "No departure within 48 hours.")}</p>}
        {deps.map((x) => (
          <form key={x.id} action={setQuay} className="flex flex-wrap items-center justify-between gap-2 border-t pt-2">
            <input type="hidden" name="departure" value={x.id} /><span><b>{x.origin} → {x.destination}</b><br />{fmtDate(x.departs_at)}{x.delay_min > 0 ? ` ${tr("(retard +", "(delay +")}${x.delay_min} min)` : ""} · {x.plate}</span>
            <span className="flex items-center gap-2"><label>{tr("Quai", "Platform")} <input name="quay" maxLength={12} defaultValue={quay.get(x.id) ?? ""} className={`${input} w-20`} /></label><button className={navy} type="submit">{tr("Annoncer", "Announce")}</button></span>
          </form>
        ))}
      </section>
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">{tr("Objets perdus et trouvés (", "Lost property (")}{live.length})</h2>
        {live.map((i) => (
          <div key={i.id} className="space-y-2 border-t pt-2">
            <p><b>{i.description}</b> · {i.status === "declare" ? tr("à chercher", "to look for") : `${tr("gardé", "kept")}${i.shelf ? ` : ${i.shelf}` : ""}`}<br />{who(i)}{i.phone ? <> · <a href={`tel:${i.phone}`} className="underline">{i.phone}</a></> : ""}</p>
            {i.status === "declare" ? (
              <form action={answerLostBus} className="flex flex-wrap gap-2"><input type="hidden" name="id" value={i.id} /><input name="note" maxLength={300} aria-label={tr("Où et quand le récupérer", "Where and when to collect it")} placeholder={tr("Où et quand le récupérer", "Where and when to collect it")} className={`${input} min-w-0 flex-1 basis-52`} /><input name="shelf" maxLength={30} aria-label={tr("Rangement", "Storage place")} placeholder={tr("Rangement", "Storage place")} className={`${input} w-28`} />
                <button name="answer" value="oui" className="rounded bg-green-700 px-3 py-2 font-bold text-white">{tr("Trouvé", "Found")}</button><button name="answer" value="non" className="rounded border px-3 py-2 font-bold">{tr("Pas trouvé", "Not found")}</button></form>
            ) : (
              <form action={returnLostBus} className="flex flex-wrap gap-2"><input type="hidden" name="id" value={i.id} /><input name="to" required minLength={2} maxLength={80} defaultValue={i.passenger ?? ""} aria-label={tr("Rendu à", "Returned to")} placeholder={tr("Rendu à (nom)", "Returned to (name)")} className={`${input} min-w-0 flex-1 basis-52`} /><button className={navy} type="submit">{tr("Objet rendu", "Item returned")}</button></form>
            )}
          </div>
        ))}
        <form action={addFound} className="flex flex-wrap gap-2 border-t pt-3"><input name="description" required minLength={5} maxLength={300} aria-label={tr("Objet trouvé", "Item found")} placeholder={tr("Objet trouvé dans un car ou en gare", "Item found on a coach or at the station")} className={`${input} min-w-0 flex-1 basis-52`} /><input name="shelf" maxLength={30} aria-label={tr("Rangement", "Storage place")} placeholder={tr("Rangement", "Storage place")} className={`${input} w-28`} /><button className={navy} type="submit">{tr("Enregistrer", "Save")}</button></form>
        {past.length > 0 && <details><summary className="cursor-pointer font-semibold">{tr("Dossiers clos (", "Closed cases (")}{past.length})</summary><ul className="divide-y">{past.map((i) => <li key={i.id} className="py-2">{i.description} · {i.status === "rendu" ? `${tr("rendu à", "returned to")} ${i.returned_to}` : tr("pas trouvé", "not found")} · {who(i)}{i.status === "non_trouve" && <form action={answerLostBus} className="mt-1 flex flex-wrap gap-2"><input type="hidden" name="id" value={i.id} /><input name="note" required maxLength={300} aria-label={tr("Où et quand le récupérer", "Where and when to collect it")} placeholder={tr("Finalement trouvé : où le récupérer ?", "Found after all: where to collect it?")} className={`${input} min-w-0 flex-1 basis-52`} /><button name="answer" value="oui" className={navy}>{tr("Trouvé", "Found")}</button></form>}</li>)}</ul></details>}
      </section>
    </div>
  );
}
