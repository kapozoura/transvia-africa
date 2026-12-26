import type { Metadata } from "next";
import Link from "next/link";
import FretNav from "@/components/FretNav";
import { monthRange } from "@/lib/csv";
import type { Company } from "@/lib/fret";
import { dayPlus, fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { answerCompany, inviteMember, removeMember, saveCompany, setCap } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Compte entreprise Fret — Transvia Africa" };
type Member = { profile_id: string; full_name: string; email: string; status: string; cap_fcfa: number; spent_fcfa: number };
const HERE = "/fret/entreprise";

export default async function FretCompanyPage({ searchParams }: { searchParams: { mois?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const month = monthRange(searchParams.mois ?? "") ? searchParams.mois! : dayPlus(0).slice(0, 7);
  const range = monthRange(month)!;
  const companies = ((await supabase.rpc("fret_my_companies")).data ?? []) as Company[];
  const mine = companies.find((c) => c.mine);
  const [people, wallet, rows] = mine
    ? await Promise.all([
        supabase.rpc("fret_company_people").then((r) => (r.data ?? []) as Member[]),
        supabase.from("wallets").select("balance_fcfa").eq("profile_id", user!.id).maybeSingle().then((r) => Number(r.data?.balance_fcfa ?? 0)),
        supabase.rpc("fret_company_rows", { p_from: range.from, p_to: range.to }).then((r) => (r.data ?? []) as { cost_fcfa: number }[]),
      ])
    : [[] as Member[], 0, [] as { cost_fcfa: number }[]];
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">Compte entreprise</h1>
      <FretNav current={HERE} ok={searchParams.ok} error={searchParams.error} />
      <p className="text-sm text-navy/70">Vos collaborateurs expédient au nom de l&apos;entreprise, dans la limite d&apos;un plafond mensuel. Tout est payé par le Wallet du responsable.</p>
      {companies.filter((c) => !c.mine).map((c) => (
        <div key={c.id} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          {c.status === "invite" ? (
            <><p><b>{c.name}</b> vous invite à expédier en son nom, jusqu&apos;à {fcfa(c.cap_fcfa)} par mois.</p>
              <form action={answerCompany} className="flex gap-2"><input type="hidden" name="company" value={c.id} /><button name="answer" value="oui" className="rounded bg-green-600 px-3 py-2 font-bold text-white">Accepter</button><button name="answer" value="non" className="rounded border px-3 py-2 font-bold">Refuser</button></form></>
          ) : (
            <><p><b>{c.name}</b> · ce mois-ci : {fcfa(c.spent_fcfa)} sur {fcfa(c.cap_fcfa)}. <Link href="/fret" className="font-semibold underline">Expédier</Link></p>
              <form action={removeMember}><input type="hidden" name="company" value={c.id} /><input type="hidden" name="profile" value={user!.id} /><button className="font-semibold underline" type="submit">Quitter</button></form></>
          )}
        </div>
      ))}
      <form action={saveCompany} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">{mine ? "Mon entreprise" : "Créer mon entreprise"}</h2>
        <div className="flex flex-wrap gap-2">
          <input name="name" required minLength={2} maxLength={80} defaultValue={mine?.name ?? ""} aria-label="Nom de l'entreprise" placeholder="Nom de l'entreprise" className="min-w-0 flex-1 rounded border px-3 py-2" />
          <input name="rccm" maxLength={40} defaultValue={mine?.rccm ?? ""} aria-label="Numéro RCCM" placeholder="Numéro RCCM (facultatif)" className="rounded border px-3 py-2" />
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Enregistrer</button>
        </div>
      </form>
      {mine && (
        <>
          <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 className="text-base font-bold">Dépenses du mois</h2>
              <form className="flex flex-wrap items-center gap-2"><input name="mois" type="month" required aria-label="Mois" defaultValue={month} pattern="20[0-9]{2}-[0-9]{2}" className="rounded border px-2 py-1" /><button className="rounded border px-3 py-1 font-bold" type="submit">Voir</button><a href={`/fret/releve?type=entreprise&mois=${month}`} className="rounded bg-navy px-3 py-1 font-bold text-white">Relevé</a></form>
            </div>
            <p>{rows.length} expédition(s) · <b>{fcfa(rows.reduce((t, r) => t + r.cost_fcfa, 0))}</b> après remboursements · solde du Wallet : {fcfa(wallet)}</p>
          </section>
          <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <h2 className="text-base font-bold">Collaborateurs ({people.length})</h2>
            {people.map((p) => (
              <div key={p.profile_id} className="space-y-1 border-t pt-2">
                <p><b>{p.full_name}</b> · {p.email}{p.status === "invite" ? " · invitation envoyée" : ` · ${fcfa(p.spent_fcfa)} ce mois-ci`}</p>
                <div className="flex flex-wrap items-center gap-3">
                  <form action={setCap} className="flex flex-wrap items-center gap-2"><input type="hidden" name="profile" value={p.profile_id} /><label>Plafond par mois <input name="cap" type="number" required min={0} max={1000000000} defaultValue={p.cap_fcfa} className="w-36 rounded border px-2 py-1" /> FCFA</label><button className="rounded border px-3 py-1 font-bold" type="submit">Changer</button></form>
                  <form action={removeMember}><input type="hidden" name="company" value={mine.id} /><input type="hidden" name="profile" value={p.profile_id} /><button className="font-semibold underline" type="submit">Retirer</button></form>
                </div>
              </div>
            ))}
            <form action={inviteMember} className="flex flex-wrap items-center gap-2 border-t pt-3">
              <input name="email" type="email" required aria-label="E-mail du collaborateur" placeholder="E-mail Transvia du collaborateur" className="min-w-0 flex-1 rounded border px-2 py-2" />
              <input name="cap" type="number" required min={0} max={1000000000} aria-label="Plafond mensuel en FCFA" placeholder="Plafond mensuel FCFA" className="w-48 rounded border px-2 py-2" />
              <button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">Inviter</button>
            </form>
          </section>
        </>
      )}
    </div>
  );
}
