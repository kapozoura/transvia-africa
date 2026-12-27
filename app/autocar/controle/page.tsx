import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import TicketScanner from "@/components/TicketScanner";
import { createClient } from "@/lib/supabase/server";
import { boardCode } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Contrôle des billets — Transvia Africa", referrer: "no-referrer" };
type Check = { departure_id: string; origin: string; destination: string; departs_at: string; ref: string; seat_no: number; passenger_name: string; boarded_at: string | null; verdict: string };
const verdicts = (tr: (fr: string, en: string) => string): Record<string, [string, string]> => ({
  valide: [tr("Billet valide", "Valid ticket"), "bg-green-700"], deja: [tr("Déjà embarqué", "Already boarded"), "bg-red-600"], annule: [tr("Billet annulé ou remplacé", "Ticket cancelled or replaced"), "bg-red-600"],
  ferme: [tr("Embarquement fermé", "Boarding closed"), "bg-red-600"], trop_tot: [tr("Valide, mais l'embarquement ouvre 2 h avant le départ", "Valid, but boarding opens 2 h before departure"), "bg-navy"],
});

export default async function ControlePage({ searchParams }: { searchParams: { b?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate } = getTr();
  const code = (searchParams.b ?? "").trim().slice(0, 40);
  const c = code ? (((await createClient().rpc("bus_check", { p_code: code })).data ?? []) as Check[])[0] : undefined;
  const intl = c ? Boolean((await createClient().from("bus_departures").select("intl").eq("id", c.departure_id).maybeSingle()).data?.intl) : false;
  const [label, color] = c ? verdicts(tr)[c.verdict] : [tr("Billet inconnu", "Unknown ticket"), "bg-red-600"];
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{tr("Contrôle des billets", "Ticket check")}</h1><Link href="/autocar/chauffeur" className="text-sm font-semibold underline">{tr("Mes départs", "My departures")}</Link></div>
      {searchParams.ok && <p role="status" className="rounded bg-green-700 p-4 text-lg font-bold text-white">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-600 p-4 text-lg font-bold text-white">{tx(searchParams.error)}</p>}
      {code && (
        <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <p className={`rounded p-3 text-center text-lg font-extrabold text-white ${color}`}>{label}</p>
          {c ? (
            <>
              <p className="text-xl font-bold">{tr("Siège", "Seat")} {c.seat_no} : {c.passenger_name}</p>
              <p className="text-sm">{c.origin} → {c.destination}, {fmtDate(c.departs_at)} · {c.ref}</p>
              {intl && <p className="rounded bg-amber/20 p-3 font-semibold">{tr("Voyage international : vérifiez que le nom du billet est celui de la pièce d'identité.", "International trip: check that the name on the ticket matches the ID.")}</p>}
              {c.boarded_at && <p className="text-sm font-semibold">{tr("Embarqué :", "Boarded:")} {fmtDate(c.boarded_at)}</p>}
              {c.verdict === "valide" && <form action={boardCode}><input type="hidden" name="code" value={code} /><button className="w-full rounded bg-green-700 px-4 py-3 text-lg font-bold text-white" type="submit">{tr("Embarquer ce voyageur", "Board this passenger")}</button></form>}
            </>
          ) : <p className="text-sm">{tr("Ce billet n'existe pas, ou il concerne un départ que vous ne contrôlez pas. Vérifiez que vous êtes connecté avec le bon compte.", "This ticket does not exist, or it is for a departure you do not check. Make sure you are signed in with the right account.")}</p>}
        </section>
      )}
      <TicketScanner />
      <p className="text-sm text-navy/70">{tr("QR code illisible ? Saisissez la référence TVB dans", "QR code unreadable? Enter the TVB reference in")} <Link href="/autocar/chauffeur" className="underline">{tr("Mes départs", "My departures")}</Link>.</p>
    </div>
  );
}
