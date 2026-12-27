import Link from "next/link";
import { getTr } from "@/lib/langue";

const PAGES = [["/covoiturage", "Chercher"], ["/covoiturage/reservations", "Mes réservations"], ["/covoiturage/conducteur", "Conducteur"], ["/covoiturage/messages", "Messages"], ["/covoiturage/groupes", "Groupes"]];

export default function CarpoolNav({ current, ok, error }: { current: string; ok?: string; error?: string }) {
  const { tx } = getTr();
  return (
    <>
      <nav aria-label="Covoiturage" className="flex flex-wrap gap-2 text-sm font-semibold">
        {PAGES.map(([href, label]) => <Link key={href} href={href} aria-current={href === current ? "page" : undefined} className={`rounded px-3 py-2 ${href === current ? "bg-navy text-white" : "bg-white shadow-sm"}`}>{tx(label)}</Link>)}
      </nav>
      {ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(ok)}</p>}
      {error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(error)}</p>}
    </>
  );
}
