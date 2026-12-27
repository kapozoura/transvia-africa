import { getTr } from "@/lib/langue";
import Link from "next/link";
import { cookies } from "next/headers";
import type { Metadata } from "next";
import TicketScanner from "@/components/TicketScanner";
import { createClient } from "@/lib/supabase/server";
import { validatePass } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Contrôle des titres — Transvia Africa", referrer: "no-referrer" };

export default async function ControlePage({ searchParams }: { searchParams: { line?: string; c?: string; ok?: string; error?: string } }) {
  const { en, tr, tx } = getTr();
  const { data } = await createClient().rpc("tp_control_lines");
  const lines = (data ?? []) as { id: string; code: string; operator: string }[];
  const code = /^\d{8}$/.test(searchParams.c ?? "") ? searchParams.c : undefined;
  const saved = searchParams.line ?? cookies().get("tv_ligne")?.value;
  const line = lines.some((l) => l.id === saved) ? saved : lines[0]?.id;
  return (
    <div className="mx-auto max-w-md space-y-4">
      <h1 className="text-2xl font-extrabold">{tr("Contrôle des titres", "Ticket inspection")}</h1>
      {searchParams.ok && <p className="rounded-xl bg-green-600 p-5 text-lg font-bold text-white">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded-xl bg-red-700 p-5 text-lg font-bold text-white">{tr("Refusé :", "Declined:")} {searchParams.error}</p>}
      {lines.length === 0 ? (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Cette page est réservée aux opérateurs et à leurs contrôleurs. Un opérateur vous ajoute avec l'e-mail de votre compte.", "This page is for operators and their inspectors. An operator adds you with your account's e-mail.")} <Link href="/transports" className="underline">{tr("Retour aux horaires", "Back to timetables")}</Link></p>
      ) : (
        <>
        {code && <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("QR code lu. Vérifiez la ligne, puis validez.", "QR code read. Check the line, then validate.")}</p>}
        <form action={validatePass} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <label className="block text-sm font-semibold">{tr("Ligne contrôlée", "Line inspected")}
            <select name="line" defaultValue={line} className="mt-1 w-full rounded border px-2 py-2">{lines.map((l) => <option key={l.id} value={l.id}>{l.code} · {l.operator}</option>)}</select>
          </label>
          <label className="block text-sm font-semibold">{tr("Code du voyageur", "Passenger's code")}
            <input key={code ?? ""} name="code" defaultValue={code} required inputMode="numeric" autoComplete="off" autoFocus maxLength={10} placeholder={tr("8 chiffres", "8 digits")} className="mt-1 w-full rounded border px-3 py-3 text-2xl tracking-widest" />
          </label>
          <button className="w-full rounded bg-green-600 px-4 py-3 font-bold text-white" type="submit">{tr("Vérifier et valider", "Check and validate")}</button>
        </form>
        <TicketScanner en={en} kind="titre" />
        </>
      )}
    </div>
  );
}
