import type { Metadata } from "next";
import Link from "next/link";
import ShotAdd from "@/components/ShotAdd";
import { safeNext } from "@/lib/errors";
import { getTr } from "@/lib/langue";
import { BUG_LEVELS } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { reportBug } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Signaler un problème — Transvia Africa" };

export default async function ReportPage({ searchParams }: { searchParams: { page?: string; error?: string } }) {
  const { tr, tx } = getTr();
  const { data: { user } } = await createClient().auth.getUser();
  const page = safeNext(searchParams.page, "");
  const field = "mt-1 block w-full rounded border px-3 py-2 font-normal";
  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <h1 className="text-2xl font-extrabold">{tr("Signaler un problème", "Report a problem")}</h1>
      <p>{tr("Dites-nous ce qui ne marche pas, avec vos mots. Votre message arrive directement à l'équipe Transvia.", "Tell us what is not working, in your own words. Your message goes straight to the Transvia team.")}</p>
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <form action={reportBug} className="space-y-4 rounded-xl bg-white p-4 shadow-sm">
        <input type="hidden" name="page" value={page} />
        <fieldset className="space-y-2"><legend className="text-sm font-semibold">{tr("C'est grave ?", "How bad is it?")}</legend>
          {Object.entries(BUG_LEVELS).map(([k, l]) => <label key={k} className="flex cursor-pointer items-center gap-2 rounded border px-3 py-2 text-sm font-semibold has-[:checked]:border-navy has-[:checked]:bg-amber/20"><input type="radio" name="level" value={k} required />{tx(l)}</label>)}
        </fieldset>
        <label className="block text-sm font-semibold">{tr("Que faisiez-vous, et que s'est-il passé ?", "What were you doing, and what happened?")}<textarea name="message" required minLength={10} maxLength={2000} rows={5} placeholder={tr("Exemple : j'ai choisi deux places, j'ai appuyé sur Payer et rien ne s'est passé.", "Example: I chose two seats, tapped Pay and nothing happened.")} className={field} /></label>
        {user ? <ShotAdd /> : (
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="text-sm font-semibold">{tr("Votre nom", "Your name")}<input name="name" required minLength={2} maxLength={80} autoComplete="name" className={field} /></label>
            <label className="text-sm font-semibold">{tr("Téléphone ou e-mail pour la réponse", "Phone or e-mail for the reply")}<input name="contact" required maxLength={120} className={field} /></label>
          </div>
        )}
        <button className="rounded bg-amber px-5 py-3 font-bold text-navy" type="submit">{tr("Envoyer", "Send")}</button>
        <p className="text-sm text-navy/70">{tr("La page et le type d'appareil sont joints automatiquement. N'écrivez jamais un mot de passe ou un code secret.", "The page and type of device are attached automatically. Never write a password or a secret code.")}</p>
      </form>
      <Link href={page || "/"} className="text-sm font-semibold underline">← {tr("Revenir à la page", "Back to the page")}</Link>
    </div>
  );
}
