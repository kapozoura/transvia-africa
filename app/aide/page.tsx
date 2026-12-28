import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import SupportThread, { TICKET_COLUMNS, type Ticket } from "@/components/SupportThread";
import { createClient } from "@/lib/supabase/server";
import { SUPPORT_CATEGORIES } from "@/lib/roles";
import { createTicket } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Aide — Transvia Africa" };

const faq = (tr: (fr: string, en: string) => string): [string, React.ReactNode][] => [
  [tr("Comment suivre un colis ou un fret ?", "How do I track a parcel or a shipment?"), <>{tr("Ouvrez la page", "Open the page")} <Link href="/suivi" className="underline">{tr("Suivi", "Tracking")}</Link> {tr("et entrez le code reçu à l'envoi (TVC pour un colis, TVF pour un fret). Pas besoin de compte.", "and enter the code you received when sending (TVC for a parcel, TVF for freight). No account needed.")}</>],
  [tr("Quand suis-je remboursé si j'annule ?", "When am I refunded if I cancel?"), <>{tr("Tout de suite, sur votre Wallet. Le montant dépend du service et du délai : voir les", "Straight away, to your Wallet. The amount depends on the service and the timing: see the")} <Link href="/conditions" className="underline">{tr("règles d'annulation", "cancellation rules")}</Link>.</>],
  [tr("Comment devenir conducteur, chauffeur ou loueur ?", "How do I become a driver or a rental owner?"), <>{tr("Dans", "In")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link>{tr(", envoyez votre pièce d'identité, puis demandez le rôle et ajoutez les documents. L'équipe Transvia les vérifie.", ", send your ID, then request the role and add the documents. The Transvia team checks them.")}</>],
  [tr("Mon document arrive à expiration, que faire ?", "My document is about to expire, what should I do?"), <>{tr("Envoyez le nouveau au même endroit que l'ancien. Vous continuez à travailler pendant la vérification.", "Send the new one in the same place as the old one. You keep working while it is being checked.")}</>],
  [tr("J'ai oublié mon mot de passe", "I forgot my password"), <>{tr("Demandez un lien sur", "Request a link on")} <Link href="/auth/oubli" className="underline">{tr("cette page", "this page")}</Link>.</>],
];

export default async function AidePage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  let tickets: Ticket[] = [];
  if (user) {
    await supabase.rpc("sup_mark_seen");
    const { data } = await supabase.from("support_tickets").select(TICKET_COLUMNS).eq("profile_id", user.id).order("updated_at", { ascending: false }).limit(20);
    tickets = (data ?? []) as Ticket[];
  }
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Aide", "Help")}</h1>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tr("En cas de danger, appelez d'abord les secours ou la police. Cette messagerie n'est pas surveillée en permanence.", "In case of danger, call the emergency services or the police first. This inbox is not watched at all times.")}</p>

      <Link href="/aide/signaler" className="block rounded-xl bg-amber/20 p-4 font-semibold underline">{tr("Quelque chose ne marche pas ? Signaler un problème", "Something not working? Report a problem")}</Link>

      {tickets.map((t) => <SupportThread key={t.id} ticket={t} />)}

      <section className="rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Questions fréquentes", "Frequent questions")}</h2>
        {faq(tr).map(([q, a]) => <details key={q} className="border-t py-2 first-of-type:border-0"><summary className="cursor-pointer font-semibold">{q}</summary><p className="mt-1 text-sm">{a}</p></details>)}
      </section>

      <form action={createTicket} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Écrire à l'équipe Transvia", "Write to the Transvia team")}</h2>
        <label className="block text-sm font-semibold">{tr("Sujet", "Subject")}
          <select name="category" className="mt-1 block w-full rounded border px-3 py-2 font-normal">{Object.entries(SUPPORT_CATEGORIES).filter(([k]) => k !== "probleme").map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
        </label>
        {!user && (
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="text-sm font-semibold">{tr("Votre nom", "Your name")}<input name="name" required minLength={2} maxLength={80} autoComplete="name" className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
            <label className="text-sm font-semibold">{tr("Téléphone ou e-mail pour la réponse", "Phone or e-mail for the reply")}<input name="contact" required maxLength={120} className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
          </div>
        )}
        <label className="block text-sm font-semibold">{tr("Référence concernée, si vous en avez une", "Reference concerned, if you have one")}<input name="service_ref" maxLength={40} placeholder="TVC-…, TVF-…, TVL-…" className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
        <label className="block text-sm font-semibold">{tr("Votre message", "Your message")}<textarea name="message" required minLength={10} maxLength={2000} rows={5} className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
        <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Envoyer", "Send")}</button>
        <p className="text-xs text-navy/70">{user ? tr("La réponse s'affichera sur cette page.", "The reply will appear on this page.") : <>{tr("Vous avez un compte ?", "Do you have an account?")} <Link href="/auth/login?next=/aide" className="underline">{tr("Connectez-vous", "Sign in")}</Link> {tr("pour suivre la réponse ici.", "to follow the reply here.")}</>} {tr("N'envoyez jamais votre mot de passe.", "Never send your password.")}</p>
      </form>
    </div>
  );
}
