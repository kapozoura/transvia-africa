import Link from "next/link";
import { dayPlus } from "@/lib/roles";

// Raccourcis et dates libres. keep : autres filtres à conserver.
export default function PeriodForm({ path, from, to, keep = {}, children }: { path: string; from: string; to: string; keep?: Record<string, string>; children?: React.ReactNode }) {
  const today = dayPlus(0);
  const presets: [string, string][] = [["Aujourd'hui", today], ["7 jours", dayPlus(-6)], ["30 jours", dayPlus(-29)], ["Ce mois", `${today.slice(0, 7)}-01`], ["Cette année", `${today.slice(0, 4)}-01-01`]];
  const extra = Object.entries(keep).filter(([, v]) => v);
  return (
    <div className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
      <div className="flex flex-wrap gap-2">
        {presets.map(([l, d]) => { const on = from === d && to === today; return <Link key={l} href={`${path}?${new URLSearchParams([...extra, ["du", d], ["au", today]])}`} aria-current={on ? "true" : undefined} className={`rounded border px-3 py-1 font-semibold ${on ? "border-navy bg-navy text-white" : ""}`}>{l}</Link>; })}
      </div>
      <form className="flex flex-wrap items-center gap-2">
        <label>Du <input name="du" type="date" required defaultValue={from} className="rounded border px-2 py-1" /></label>
        <label>au <input name="au" type="date" required defaultValue={to} className="rounded border px-2 py-1" /></label>
        {children}
        <button className="rounded bg-navy px-4 py-1 font-bold text-white" type="submit">Afficher</button>
      </form>
    </div>
  );
}
