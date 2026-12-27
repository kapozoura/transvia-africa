import type { Metadata } from "next";
import AdminNav from "@/components/AdminNav";
import { EMERGENCY_LABELS } from "@/lib/pays";
import { fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { setCountry, setDistance, setNumbers } from "../equipe-actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Pays — Transvia Africa" };
type Country = { code: string; name: string; open: boolean; changed_at: string | null; numbers: Record<string, string>; cities: string[]; routes: { a: string; b: string; km: number }[]; departures: number };

export default async function CountriesPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { data, error } = await createClient().rpc("country_list");
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/pays" ok={searchParams.ok} error={searchParams.error ?? error?.message} />
      <h1 className="text-2xl font-extrabold">Pays</h1>
      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <p>Un pays ouvert propose l&apos;autocar, le covoiturage, les colis, le fret et la location entre ses villes, et l&apos;autocar vers les autres pays ouverts. Le VTC reste à Abidjan. Tout se paie en FCFA, même au Ghana et en Guinée qui ont leur propre monnaie.</p>
        <p className="font-semibold">Avant d&apos;ouvrir un pays, vérifiez sur place : l&apos;autorisation d&apos;exercer, la sécurité des routes, l&apos;assurance, les distances et les numéros de secours. Les distances et les numéros proposés ici sont à confirmer.</p>
      </section>
      {((data ?? []) as Country[]).map((c) => (
        <section key={c.code} className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
          <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-base font-bold">{c.name} <span className={c.open ? "text-green-700" : "text-navy/70"}>· {c.open ? "ouvert" : "fermé"}</span></h2>
            {c.code !== "CI" && <form action={setCountry}><input type="hidden" name="code" value={c.code} /><button name="open" value={c.open ? "non" : "oui"} className={`rounded px-4 py-2 font-bold ${c.open ? "border border-red-600 text-red-700" : "bg-green-700 text-white"}`}>{c.open ? "Fermer" : "Ouvrir"} {c.name}</button></form>}</div>
          <p>{c.cities.join(", ")} · {c.departures} départ(s) d&apos;autocar à venir{c.changed_at ? ` · dernier changement : ${fmtDate(c.changed_at)}` : ""}</p>
          <details><summary className="cursor-pointer font-semibold">Numéros de secours : {Object.keys(EMERGENCY_LABELS).filter((k) => c.numbers[k]).map((k) => `${EMERGENCY_LABELS[k]} ${c.numbers[k]}`).join(", ")}</summary>
            <form action={setNumbers} className="mt-2 grid gap-2 sm:grid-cols-3"><input type="hidden" name="code" value={c.code} />
              {Object.entries(EMERGENCY_LABELS).map(([k, l]) => <label key={k}>{l}<input name={k} inputMode="tel" maxLength={18} defaultValue={c.numbers[k] ?? ""} className="mt-1 block w-full rounded border px-2 py-2" /></label>)}
              <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Enregistrer les numéros</button></form></details>
          <details><summary className="cursor-pointer font-semibold">Distances entre les villes ({c.routes.length})</summary>
            {c.open ? <><ul className="mt-2">{c.routes.map((r) => <li key={r.a + r.b} className="border-t py-1">{r.a} ↔ {r.b} : <b>{r.km} km</b></li>)}</ul><p className="mt-1 text-navy/70">Les prix en dépendent : une distance se change seulement quand le pays est fermé.</p></>
              : c.routes.map((r) => <form key={r.a + r.b} action={setDistance} className="mt-2 flex flex-wrap items-center justify-between gap-2 border-t pt-2"><input type="hidden" name="a" value={r.a} /><input type="hidden" name="b" value={r.b} /><span>{r.a} ↔ {r.b}</span><span className="flex items-center gap-2"><input name="km" type="number" required min={5} max={3000} defaultValue={r.km} aria-label={`Distance ${r.a} ${r.b} en km`} className="w-24 rounded border px-2 py-1" /> km <button className="rounded border px-3 py-1 font-bold" type="submit">Changer</button></span></form>)}
          </details>
        </section>
      ))}
    </div>
  );
}
