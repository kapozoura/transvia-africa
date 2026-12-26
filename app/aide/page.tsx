import type { Metadata } from "next";
import Link from "next/link";
import SupportThread, { TICKET_COLUMNS, type Ticket } from "@/components/SupportThread";
import { createClient } from "@/lib/supabase/server";
import { SUPPORT_CATEGORIES } from "@/lib/roles";
import { createTicket } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Aide — Transvia Africa" };

const FAQ: [string, React.ReactNode][] = [
  ["Comment suivre un colis ou un fret ?", <>Ouvrez la page <Link href="/suivi" className="underline">Suivi</Link> et entrez le code reçu à l&apos;envoi (TVC pour un colis, TVF pour un fret). Pas besoin de compte.</>],
  ["Quand suis-je remboursé si j'annule ?", <>Tout de suite, sur votre Wallet. Le montant dépend du service et du délai : voir les <Link href="/conditions" className="underline">règles d&apos;annulation</Link>.</>],
  ["Comment devenir conducteur, chauffeur ou loueur ?", <>Dans <Link href="/compte" className="underline">Mon compte</Link>, envoyez votre pièce d&apos;identité, puis demandez le rôle et ajoutez les documents. L&apos;équipe Transvia les vérifie.</>],
  ["Mon document arrive à expiration, que faire ?", <>Envoyez le nouveau au même endroit que l&apos;ancien. Vous continuez à travailler pendant la vérification.</>],
  ["J'ai oublié mon mot de passe", <>Demandez un lien sur <Link href="/auth/oubli" className="underline">cette page</Link>.</>],
];

export default async function AidePage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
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
      <h1 className="text-2xl font-extrabold">Aide</h1>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">En cas de danger, appelez d&apos;abord les secours ou la police. Cette messagerie n&apos;est pas surveillée en permanence.</p>

      {tickets.map((t) => <SupportThread key={t.id} ticket={t} />)}

      <section className="rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">Questions fréquentes</h2>
        {FAQ.map(([q, a]) => <details key={q} className="border-t py-2 first-of-type:border-0"><summary className="cursor-pointer font-semibold">{q}</summary><p className="mt-1 text-sm">{a}</p></details>)}
      </section>

      <form action={createTicket} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">Écrire à l&apos;équipe Transvia</h2>
        <label className="block text-sm font-semibold">Sujet
          <select name="category" className="mt-1 block w-full rounded border px-3 py-2 font-normal">{Object.entries(SUPPORT_CATEGORIES).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
        </label>
        {!user && (
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="text-sm font-semibold">Votre nom<input name="name" required minLength={2} maxLength={80} autoComplete="name" className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
            <label className="text-sm font-semibold">Téléphone ou e-mail pour la réponse<input name="contact" required maxLength={120} className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
          </div>
        )}
        <label className="block text-sm font-semibold">Référence concernée, si vous en avez une<input name="service_ref" maxLength={40} placeholder="TVC-…, TVF-…, TVL-…" className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
        <label className="block text-sm font-semibold">Votre message<textarea name="message" required minLength={10} maxLength={2000} rows={5} className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
        <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Envoyer</button>
        <p className="text-xs text-navy/60">{user ? "La réponse s'affichera sur cette page." : <>Vous avez un compte ? <Link href="/auth/login?next=/aide" className="underline">Connectez-vous</Link> pour suivre la réponse ici.</>} N&apos;envoyez jamais votre mot de passe.</p>
      </form>
    </div>
  );
}
