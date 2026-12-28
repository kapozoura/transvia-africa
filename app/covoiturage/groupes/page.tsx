import { getTr } from "@/lib/langue";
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
  const { tr, tx } = getTr();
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
      <h1 className="text-2xl font-extrabold">{tr("Groupes de covoiturage", "Carpooling groups")}</h1>
      <CarpoolNav current="/covoiturage/groupes" ok={searchParams.ok} error={searchParams.error} />
      <p className="text-sm">{tr("Un trajet de groupe n'est visible que par ses membres : campus, entreprise, événement ou trajet domicile-travail.", "A group trip is only visible to its members: campus, company, event or commute.")}</p>

      {circles.map((c) => (
        <section key={c.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p className="text-base font-bold">{c.name} <span className="text-sm font-normal">· {tx(CIRCLE_KINDS[c.kind])} · {c.members} {tr("membre(s)", "member(s)")}</span></p>
          {c.code && <p>{tr("Code à partager :", "Code to share:")} <b className="text-lg tracking-widest">{c.code}</b>{tr(". Toute personne qui l'a peut rejoindre le groupe.", ". Anyone who has it can join the group.")}</p>}
          {(c.people ?? []).length > 0 && (
            <details><summary className="cursor-pointer font-semibold underline">{tr("Membres", "Members")}</summary>
              {c.people!.map((p) => <form key={p.id} action={leaveCircle} className="flex items-center justify-between border-t py-1"><input type="hidden" name="circle" value={c.id} /><input type="hidden" name="profile" value={p.id} /><span>{p.name || tr("Sans nom", "No name")}</span><button className="underline" type="submit">{tr("Retirer", "Remove")}</button></form>)}
            </details>
          )}
          <form action={c.mine ? closeCircle : leaveCircle}><input type="hidden" name="circle" value={c.id} /><button className="font-semibold underline" type="submit">{c.mine ? tr("Fermer le groupe", "Close the group") : tr("Quitter le groupe", "Leave the group")}</button></form>
        </section>
      ))}

      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <form action={joinCircle} className="flex flex-wrap gap-2"><input name="code" required minLength={6} maxLength={9} aria-label={tr("Code du groupe", "Group code")} placeholder={tr("Code du groupe", "Group code")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2 uppercase" /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Rejoindre", "Join")}</button></form>
        <form action={createCircle} className="flex flex-wrap gap-2 border-t pt-3">
          <input name="name" required minLength={3} maxLength={60} aria-label={tr("Nom du nouveau groupe", "Name of the new group")} placeholder={tr("Nom du nouveau groupe", "Name of the new group")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" />
          <select name="kind" aria-label={tr("Type", "Type")} className="rounded border px-2 py-2">{Object.entries(CIRCLE_KINDS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
          <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Créer", "Create")}</button>
        </form>
      </section>

      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">{tr("Trajets entre femmes", "Women-only trips")}</h2>
        <p>{tr("Conductrice et passagères ont un accès vérifié. L'équipe le contrôle avec votre pièce d'identité et n'enregistre que sa décision.", "The driver and the passengers have verified access. The team checks it with your ID and only records its decision.")}</p>
        {women ? <p className="font-semibold">{women.status === "valide" ? tr("Votre accès est activé.", "Your access is active.") : women.status === "refuse" ? <>{tr("Accès refusé. Une erreur ?", "Access declined. A mistake?")} <Link href="/aide" className="underline">{tr("Écrivez-nous", "Write to us")}</Link>.</> : tr("Demande en cours de vérification.", "Request being checked.")}</p>
          : me?.id_verified ? <form action={askWomen}><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Demander l'accès", "Request access")}</button></form>
          : <p>{tr("Faites d'abord vérifier votre identité depuis", "First have your identity verified from")} <Link href="/compte" className="font-semibold underline">{tr("Mon compte", "My account")}</Link>.</p>}
      </section>
    </div>
  );
}
