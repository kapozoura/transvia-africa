import type { Metadata } from "next";
import Link from "next/link";
import AdminNav from "@/components/AdminNav";
import SupportThread, { TICKET_COLUMNS, type Ticket } from "@/components/SupportThread";
import { waLink } from "@/lib/phone";
import { fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { fixError, setSim } from "../equipe-actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Retours et pannes — Transvia Africa" };
type Board = {
  errors: { id: number; kind: string; page: string; message: string; device: string | null; hits: number; people: number; first_at: string; last_at: string; last_by: string | null; who: string | null }[];
  testers: { id: string; who: string; phone: string | null; since: string; seen: string | null; device: string | null; topped: boolean; bought: number; partner: boolean; bugs: number; steps: number }[];
};
type Sim = { on: boolean; mode: string; at: string | null; done: number; error: string | null; accounts: number };
const KIND: Record<string, string> = { page: "Page qui ne s'affiche pas", script: "Erreur dans la page", action: "Formulaire refusé pour un problème technique", lecture: "Information impossible à lire" };
const RANK: Record<string, number> = { bloque: 0, genant: 1, idee: 2 };

export default async function FeedbackPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const [board, sim, role, open] = await Promise.all([supabase.rpc("err_board"), supabase.rpc("sim_state"), supabase.rpc("pil_role"), supabase.from("support_tickets").select(TICKET_COLUMNS).eq("category", "probleme").eq("status", "ouverte").order("created_at").limit(100)]);
  const b = board.data as Board | null;
  const s = sim.data as Sim | null;
  const active = Boolean(s && s.on && s.mode === "essai" && s.accounts > 0);
  const tickets = ((open.data ?? []) as Ticket[]).sort((x, y) => (RANK[x.level ?? ""] ?? 1) - (RANK[y.level ?? ""] ?? 1));
  const card = "space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm";
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/retours" ok={searchParams.ok} error={searchParams.error ?? board.error?.message ?? sim.error?.message ?? open.error?.message} />
      <h1 className="text-2xl font-extrabold">Retours et pannes</h1>
      {s && (
        <section className={card}><h2 className="text-base font-bold">Partenaires d&apos;essai : {active ? "ils répondent tout seuls" : "ils ne répondent pas"}</h2>
          <p className="text-navy/70">Quand un testeur commande une course, un colis, un camion, une voiture ou un covoiturage, un partenaire fictif accepte en une ou deux minutes, puis va jusqu&apos;au bout avec les vraies règles du site. Il ne prend jamais les demandes des autres comptes fictifs.</p>
          {!active && <p className="font-semibold">{!s.on ? "Coupés par le Fondateur." : s.accounts === 0 ? "Les comptes fictifs sont effacés." : "Les paiements ne sont pas en mode essai."}</p>}
          <p>{s.done} action(s) faites{s.at ? `, dernier passage le ${fmtDate(s.at)}` : ", pas encore de passage"}.{s.error && <span className="block break-words text-red-700">Dernier refus : {s.error}</span>}</p>
          {role.data === "fondateur" && <form action={setSim}><button name="on" value={s.on ? "non" : "oui"} className="rounded border border-navy px-4 py-2 font-bold" type="submit">{s.on ? "Les couper" : "Les faire répondre"}</button></form>}
        </section>)}
      <h2 className="font-bold">Problèmes signalés ({tickets.length})</h2>
      {tickets.length === 0 && <p className="text-sm">Rien à traiter.</p>}
      {tickets.map((t) => <SupportThread key={t.id} ticket={t} admin />)}
      {b && (
        <>
          <section className={card}><h2 className="text-base font-bold">Pannes notées par le site ({b.errors.length})</h2><p className="text-navy/70">Le site les enregistre tout seul. Demandez à Claude « corrige les retours » : il lira cette liste. Une panne marquée réglée revient si elle se reproduit.</p>
            {b.errors.length === 0 ? <p>Aucune panne.</p> : <ul>{b.errors.map((e) => (
              <li key={e.id} className="space-y-2 border-t py-3"><p><b>{KIND[e.kind]}</b> · <span className="break-all">{e.page}</span><span className="block break-words">{e.message}</span><span className="block text-navy/70">{e.hits} fois, {e.people} personne(s) connectée(s) · dernière le {fmtDate(e.last_at)}{e.device ? ` · ${e.device}` : ""}</span></p>
                <div className="flex flex-wrap items-center gap-4">{e.last_by && e.who && <Link href={`/admin/dossier/${e.last_by}`} className="font-semibold underline">{e.who}</Link>}<form action={fixError}><input type="hidden" name="id" value={e.id} /><button className="rounded border border-navy px-3 py-2 font-bold" type="submit">Marquer réglée</button></form></div></li>))}</ul>}
          </section>
          <section className={card}><h2 className="text-base font-bold">Vraies personnes inscrites ({b.testers.length})</h2><p className="text-navy/70">Pour voir qui est bloqué et qui a pu aller jusqu&apos;au bout.</p>
            {b.testers.length === 0 ? <p>Personne pour le moment. Envoyez à vos testeurs l&apos;adresse transvia-africa.vercel.app/essai.</p> : <ul>{b.testers.map((t) => (
              <li key={t.id} className="space-y-2 border-t py-3"><p className="flex flex-wrap justify-between gap-2"><Link href={`/admin/dossier/${t.id}`} className="font-bold underline">{t.who || "Sans nom"}</Link><span>{t.device ?? "appareil inconnu"}</span></p>
                <p className="text-navy/70">Inscrit le {fmtDate(t.since)}{t.seen ? ` · dernière connexion le ${fmtDate(t.seen)}` : ""}</p>
                <p className="flex flex-wrap gap-x-4 gap-y-1 font-semibold"><span>{t.steps} étape(s) sur 10 du guide</span><span className={t.topped ? "text-green-700" : ""}>{t.topped ? "✓ a rechargé" : "n'a pas rechargé"}</span><span className={Number(t.bought) > 0 ? "text-green-700" : ""}>{Number(t.bought) > 0 ? `✓ ${t.bought} achat(s)` : "aucun achat"}</span>{t.partner && <span>✓ partenaire en cours</span>}{Number(t.bugs) > 0 && <span className="text-red-700">{t.bugs} problème(s)</span>}{t.phone && <a href={waLink(t.phone.replace(/[ .-]/g, ""), `Bonjour ${t.who.split(" ")[0]}, merci de tester Transvia. Avez-vous rencontré un problème ?`)} target="_blank" rel="noreferrer" className="underline">WhatsApp</a>}</p></li>))}</ul>}
          </section>
        </>
      )}
    </div>
  );
}
