import type { Metadata } from "next";
import Link from "next/link";
import CarpoolNav from "@/components/CarpoolNav";
import { CIRCLE_KINDS } from "@/lib/carpool";
import { createClient } from "@/lib/supabase/server";
import { askWomen, closeCircle, createCircle, joinCircle, leaveCircle } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Groupes de covoiturage — Transvia Africa" };

type Circle = { id: string; name: string; kind: string; code: string | null; mine: boolean; members: number; people: { id: string; name: string }[] | null };

export default async function GroupsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data }, { data: women }, { data: me }] = await Promise.all([
    supabase.rpc("carpool_my_circles"), supabase.from("carpool_women").select("status").eq("profile_id", user!.id).maybeSingle(), supabase.from("profiles").select("id_verified").eq("id", user!.id).maybeSingle(),
  ]);
  const circles = (data ?? []) as Circle[];
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-extrabold">Groupes de covoiturage</h1>
      <CarpoolNav current="/covoiturage/groupes" ok={searchParams.ok} error={searchParams.error} />
      <p className="text-sm">Un trajet de groupe n&apos;est visible que par ses membres : campus, entreprise, événement ou trajet domicile-travail.</p>

      {circles.map((c) => (
        <section key={c.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p className="text-base font-bold">{c.name} <span className="text-sm font-normal">· {CIRCLE_KINDS[c.kind]} · {c.members} membre(s)</span></p>
          {c.code && <p>Code à partager : <b className="text-lg tracking-widest">{c.code}</b>. Toute personne qui l&apos;a peut rejoindre le groupe.</p>}
          {(c.people ?? []).length > 0 && (
            <details><summary className="cursor-pointer font-semibold underline">Membres</summary>
              {c.people!.map((p) => <form key={p.id} action={leaveCircle} className="flex items-center justify-between border-t py-1"><input type="hidden" name="circle" value={c.id} /><input type="hidden" name="profile" value={p.id} /><span>{p.name || "Sans nom"}</span><button className="underline" type="submit">Retirer</button></form>)}
            </details>
          )}
          <form action={c.mine ? closeCircle : leaveCircle}><input type="hidden" name="circle" value={c.id} /><button className="font-semibold underline" type="submit">{c.mine ? "Fermer le groupe" : "Quitter le groupe"}</button></form>
        </section>
      ))}

      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <form action={joinCircle} className="flex flex-wrap gap-2"><input name="code" required minLength={6} maxLength={9} aria-label="Code du groupe" placeholder="Code du groupe" className="min-w-0 flex-1 rounded border px-3 py-2 uppercase" /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Rejoindre</button></form>
        <form action={createCircle} className="flex flex-wrap gap-2 border-t pt-3">
          <input name="name" required minLength={3} maxLength={60} aria-label="Nom du nouveau groupe" placeholder="Nom du nouveau groupe" className="min-w-0 flex-1 rounded border px-3 py-2" />
          <select name="kind" aria-label="Type" className="rounded border px-2 py-2">{Object.entries(CIRCLE_KINDS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Créer</button>
        </form>
      </section>

      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Trajets entre femmes</h2>
        <p>Conductrice et passagères ont un accès vérifié. L&apos;équipe le contrôle avec votre pièce d&apos;identité et n&apos;enregistre que sa décision.</p>
        {women ? <p className="font-semibold">{women.status === "valide" ? "Votre accès est activé." : women.status === "refuse" ? <>Accès refusé. Une erreur ? <Link href="/aide" className="underline">Écrivez-nous</Link>.</> : "Demande en cours de vérification."}</p>
          : me?.id_verified ? <form action={askWomen}><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Demander l&apos;accès</button></form>
          : <p>Faites d&apos;abord vérifier votre identité depuis <Link href="/compte" className="font-semibold underline">Mon compte</Link>.</p>}
      </section>
    </div>
  );
}
