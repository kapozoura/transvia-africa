import Link from "next/link";
import { getTr } from "@/lib/langue";

// Entête commun des pages de la gare (équipe de la compagnie).
export default function StationNav({ title, current, ok, error }: { title: string; current: string; ok?: string; error?: string }) {
  const { tr, tx } = getTr();
  const links = [["/autocar/compagnie", tr("Ma compagnie", "My company")], ["/autocar/guichet", tr("Guichet", "Ticket desk")], ["/autocar/bagages", tr("Bagages", "Bags")], ["/autocar/file", tr("File d'attente", "Queue")], ["/colis/gare", tr("Colis en gare", "Parcels at the station")]];
  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-2 print:hidden">
        <h1 className="text-2xl font-extrabold">{title}</h1>
        <nav className="flex flex-wrap gap-3 text-sm font-semibold">{links.filter(([h]) => h !== current).map(([h, l]) => <Link key={h} href={h} className="underline">{l}</Link>)}</nav>
      </div>
      {ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700 print:hidden">{tx(ok)}</p>}
      {error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700 print:hidden">{tx(error)}</p>}
    </>
  );
}
export function NotStation() {
  const { tr } = getTr();
  return <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Cette page est pour l'équipe d'une compagnie.", "This page is for the team of a coach company.")} <Link href="/autocar" className="underline">{tr("Retour aux autocars", "Back to coaches")}</Link></p>;
}
