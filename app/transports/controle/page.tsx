import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { validatePass } from "../actions";

export const dynamic = "force-dynamic";

export default async function ControlePage({ searchParams }: { searchParams: { line?: string; ok?: string; error?: string } }) {
  const { data } = await createClient().rpc("tp_control_lines");
  const lines = (data ?? []) as { id: string; code: string; operator: string }[];
  return (
    <div className="mx-auto max-w-md space-y-4">
      <h1 className="text-2xl font-extrabold">Contrôle des titres</h1>
      {searchParams.ok && <p className="rounded-xl bg-green-600 p-5 text-lg font-bold text-white">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded-xl bg-red-700 p-5 text-lg font-bold text-white">Refusé : {searchParams.error}</p>}
      {lines.length === 0 ? (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">Cette page est réservée aux opérateurs et à leurs contrôleurs. Un opérateur vous ajoute avec l&apos;e-mail de votre compte. <Link href="/transports" className="underline">Retour aux horaires</Link></p>
      ) : (
        <form action={validatePass} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <label className="block text-sm font-semibold">Ligne contrôlée
            <select name="line" defaultValue={searchParams.line ?? lines[0].id} className="mt-1 w-full rounded border px-2 py-2">{lines.map((l) => <option key={l.id} value={l.id}>{l.code} · {l.operator}</option>)}</select>
          </label>
          <label className="block text-sm font-semibold">Code du voyageur
            <input name="code" required inputMode="numeric" autoComplete="off" autoFocus maxLength={10} placeholder="8 chiffres" className="mt-1 w-full rounded border px-3 py-3 text-2xl tracking-widest" />
          </label>
          <button className="w-full rounded bg-green-600 px-4 py-3 font-bold text-white" type="submit">Vérifier et valider</button>
        </form>
      )}
    </div>
  );
}
