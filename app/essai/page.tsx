import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import Icon from "@/components/Icon";
import { getTr } from "@/lib/langue";
import { DONNEES_ESSAI } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { testIdentity } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Guide du testeur — Transvia Africa" };
type Guide = { identity: "vraie" | "essai" | "aucune"; open: boolean; sim: boolean; steps: Record<string, "fait" | "en_cours" | "a_faire"> };

export default async function GuidePage({ searchParams: s }: { searchParams: { ok?: string; error?: string } }) {
  if (!DONNEES_ESSAI) redirect("/");
  const { tr, tx } = getTr();
  const supabase = createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const { data, error } = user ? await supabase.rpc("guide_mine") : { data: null, error: null };
  const g = data as Guide | null;
  const steps: [string, string, string, string, string][] = [
    ["recharge", "wallet", "/wallet", tr("Recharger votre Wallet", "Top up your Wallet"), tr("Choisissez Wave, Orange Money ou MTN et 50 000 FCFA. L'argent est fictif : rien n'est pris sur votre téléphone.", "Choose Wave, Orange Money or MTN and 50,000 FCFA. The money is fictitious: nothing is taken from your phone.")],
    ["vtc", "vtc", "/vtc", tr("Commander une course VTC", "Order a city ride"), tr("Laissez la date vide pour partir maintenant. Un chauffeur accepte en une ou deux minutes ; la course se termine toute seule en 10 minutes environ.", "Leave the date empty to leave now. A driver accepts within one or two minutes; the ride ends by itself in about 10 minutes.")],
    ["autocar", "autocar", "/autocar", tr("Acheter un billet d'autocar", "Buy a coach ticket"), tr("Choisissez un départ et un siège, puis ouvrez votre billet avec son QR code.", "Choose a departure and a seat, then open your ticket with its QR code.")],
    ["covoiturage", "covoiturage", "/covoiturage", tr("Réserver un covoiturage", "Book a carpool"), tr("Réservez une place, puis écrivez au conducteur : il répond tout seul.", "Book a seat, then write to the driver: he answers by himself.")],
    ["colis", "colis", "/colis", tr("Envoyer un colis", "Send a parcel"), tr("Choisissez un départ, inventez un destinataire, puis suivez chaque étape.", "Choose a departure, make up a recipient, then follow each step.")],
    ["location", "location", "/location", tr("Louer une voiture", "Rent a car"), tr("Il faut l'identité d'essai ci-dessus. La caution est bloquée, puis rendue au retour.", "You need the test identity above. The deposit is held, then given back on return.")],
    ["fret", "fret", "/fret", tr("Demander un camion", "Request a truck"), tr("Essayez le prix fixe, ou comparez les offres de plusieurs transporteurs.", "Try the fixed price, or compare offers from several carriers.")],
    ["transports", "transports", "/transports", tr("Acheter un ticket de transport public", "Buy a public transport ticket"), tr("Cherchez une ligne, puis achetez un ticket ou un pass.", "Find a line, then buy a ticket or a pass.")],
    ["retrait", "wallet", "/wallet/retrait", tr("Retirer de l'argent", "Withdraw money"), tr("Il faut l'identité d'essai ci-dessus. Rien n'arrive sur votre téléphone.", "You need the test identity above. Nothing reaches your phone.")],
    ["avis", "alertes", "/aide/signaler?page=/essai", tr("Donner votre avis", "Give your opinion"), tr("Dites ce qui vous a gêné ou plu, même en une phrase.", "Tell us what bothered you or what you liked, even in one sentence.")],
  ];
  const state = (k: string) => g?.steps[k] ?? "a_faire", done = steps.filter(([k]) => state(k) !== "a_faire").length;
  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <h1 className="text-2xl font-extrabold">{tr("Guide du testeur", "Tester's guide")}</h1>
      <p>{tr("Merci de nous aider. Essayez ces étapes dans l'ordre que vous voulez : comptez 20 minutes, et arrêtez-vous quand vous voulez.", "Thank you for helping us. Try these steps in any order: allow 20 minutes, and stop whenever you like.")}</p>
      {s.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(s.ok)}</p>}
      {(s.error || error) && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{s.error ? tx(s.error) : tr("La liste n'a pas pu être chargée : rechargez la page.", "The list could not be loaded: please reload the page.")}</p>}
      <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("N'envoyez aucun vrai document et choisissez un mot de passe que vous n'utilisez pas ailleurs. Vos essais seront effacés avant l'ouverture.", "Do not send any real document and choose a password you do not use elsewhere. Your tests will be erased before the launch.")}</p>
      {!user && <div className="flex flex-wrap gap-3"><Link href="/auth/signup?next=/essai" className="rounded bg-amber px-4 py-2 font-bold text-navy">{tr("Créer mon compte", "Create my account")}</Link><Link href="/auth/login?next=/essai" className="rounded border border-navy/30 px-4 py-2 font-semibold">{tr("Se connecter", "Sign in")}</Link></div>}
      {g && !g.sim && <p className="rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">{tr("Les partenaires fictifs sont en pause : vos demandes attendent une vraie personne.", "The fictitious partners are paused: your requests wait for a real person.")}</p>}
      {g && g.open && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Identité d'essai", "Test identity")}</h2>
          {g.identity !== "aucune" ? <p className="font-semibold text-green-700">✓ {g.identity === "essai" ? tr("Active : vous pouvez louer une voiture fictive et retirer de l'argent fictif.", "Active: you can rent a fictitious car and withdraw fictitious money.") : tr("Inutile pour vous : votre identité est déjà vérifiée.", "Not needed: your identity is already verified.")}</p> : <>
            <p>{tr("Louer une voiture et retirer de l'argent demandent normalement une pièce d'identité. Pour l'essai, un bouton suffit.", "Renting a car and withdrawing money normally require an ID. For the test, one button is enough.")}</p>
            <form action={testIdentity}><button className="rounded bg-navy px-4 py-3 font-bold text-white" type="submit">{tr("Activer mon identité d'essai", "Turn on my test identity")}</button></form></>}
        </section>)}
      {g && <div><p className="text-sm font-bold">{done} / {steps.length} {tr("étapes essayées", "steps tried")}</p><div className="mt-1 h-2 rounded bg-navy/10" aria-hidden><div className="h-2 rounded bg-green-700" style={{ width: `${(done * 100) / steps.length}%` }} /></div></div>}
      <ol className="space-y-3">
        {steps.map(([k, icon, href, label, text]) => (
          <li key={k}><Link href={href} className="flex items-start gap-3 rounded-xl bg-white p-4 shadow-sm hover:ring-2 hover:ring-amber"><Icon name={icon} /><span className="min-w-0 flex-1"><span className="block font-bold">{label}</span><span className="block text-sm text-navy/70">{text}</span>
            {state(k) !== "a_faire" && <span className="mt-1 block text-sm font-semibold text-green-700">{state(k) === "fait" ? `✓ ${tr("Fait", "Done")}` : `… ${tr("Commencé : la suite se fait toute seule", "Started: the rest happens by itself")}`}</span>}</span></Link></li>))}
      </ol>
    </div>
  );
}
