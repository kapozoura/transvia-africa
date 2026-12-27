import Link from "next/link";
import { dayPlus } from "@/lib/roles";

// Raccourcis et dates libres. keep : autres filtres à conserver.
export default function PeriodForm({ path, from, to, keep = {}, en = false, children }: { path: string; from: string; to: string; keep?: Record<string, string>; en?: boolean; children?: React.ReactNode }) {
  const today = dayPlus(0);
  const tr = (fr: string, e: string) => (en ? e : fr);
  const presets: [string, string][] = [[tr("Aujourd'hui", "Today"), today], [tr("7 jours", "7 days"), dayPlus(-6)], [tr("30 jours", "30 days"), dayPlus(-29)], [tr("Ce mois", "This month"), `${today.slice(0, 7)}-01`], [tr("Cette année", "This year"), `${today.slice(0, 4)}-01-01`]];
  const extra = Object.entries(keep).filter(([, v]) => v);
  return (
    <div className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
      <div className="flex flex-wrap gap-2">
        {presets.map(([l, d]) => { const on = from === d && to === today; return <Link key={l} href={`${path}?${new URLSearchParams([...extra, ["du", d], ["au", today]])}`} aria-current={on ? "true" : undefined} className={`rounded border px-3 py-1 font-semibold ${on ? "border-navy bg-navy text-white" : ""}`}>{l}</Link>; })}
      </div>
      <form className="flex flex-wrap items-center gap-2">
        <label>{tr("Du", "From")} <input name="du" type="date" required defaultValue={from} className="rounded border px-2 py-1" /></label>
        <label>{tr("au", "to")} <input name="au" type="date" required defaultValue={to} className="rounded border px-2 py-1" /></label>
        {children}
        <button className="rounded bg-navy px-4 py-1 font-bold text-white" type="submit">{tr("Afficher", "Show")}</button>
      </form>
    </div>
  );
}
