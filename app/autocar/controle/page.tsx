import type { Metadata } from "next";
import Link from "next/link";
import TicketScanner from "@/components/TicketScanner";
import { createClient } from "@/lib/supabase/server";
import { fmtDate } from "@/lib/roles";
import { boardCode } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Contrôle des billets — Transvia Africa", referrer: "no-referrer" };
type Check = { origin: string; destination: string; departs_at: string; ref: string; seat_no: number; passenger_name: string; boarded_at: string | null; verdict: string };
const VERDICT: Record<string, [string, string]> = {
  valide: ["Billet valide", "bg-green-600"], deja: ["Déjà embarqué", "bg-red-600"], annule: ["Billet annulé ou remplacé", "bg-red-600"],
  ferme: ["Embarquement fermé", "bg-red-600"], trop_tot: ["Valide, mais l'embarquement ouvre 2 h avant le départ", "bg-navy"],
};

export default async function ControlePage({ searchParams }: { searchParams: { b?: string; ok?: string; error?: string } }) {
  const code = (searchParams.b ?? "").trim().slice(0, 40);
  const c = code ? (((await createClient().rpc("bus_check", { p_code: code })).data ?? []) as Check[])[0] : undefined;
  const [label, color] = c ? VERDICT[c.verdict] : ["Billet inconnu", "bg-red-600"];
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">Contrôle des billets</h1><Link href="/autocar/chauffeur" className="text-sm font-semibold underline">Mes départs</Link></div>
      {searchParams.ok && <p role="status" className="rounded bg-green-600 p-4 text-lg font-bold text-white">{searchParams.ok}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-600 p-4 text-lg font-bold text-white">{searchParams.error}</p>}
      {code && (
        <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <p className={`rounded p-3 text-center text-lg font-extrabold text-white ${color}`}>{label}</p>
          {c ? (
            <>
              <p className="text-xl font-bold">Siège {c.seat_no} : {c.passenger_name}</p>
              <p className="text-sm">{c.origin} → {c.destination}, {fmtDate(c.departs_at)} · {c.ref}</p>
              {c.boarded_at && <p className="text-sm font-semibold">Embarqué : {fmtDate(c.boarded_at)}</p>}
              {c.verdict === "valide" && <form action={boardCode}><input type="hidden" name="code" value={code} /><button className="w-full rounded bg-green-600 px-4 py-3 text-lg font-bold text-white" type="submit">Embarquer ce voyageur</button></form>}
            </>
          ) : <p className="text-sm">Ce billet n&apos;existe pas, ou il concerne un départ que vous ne contrôlez pas. Vérifiez que vous êtes connecté avec le bon compte.</p>}
        </section>
      )}
      <TicketScanner />
      <p className="text-sm text-navy/70">QR code illisible ? Saisissez la référence TVB dans <Link href="/autocar/chauffeur" className="underline">Mes départs</Link>.</p>
    </div>
  );
}
