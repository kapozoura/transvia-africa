import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import Icon from "@/components/Icon";
import { getTr } from "@/lib/langue";
import { DONNEES_ESSAI } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { testIdentity, toggleSpace } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Guide du testeur — Transvia Africa" };
type Guide = { identity: "vraie" | "essai" | "aucune"; open: boolean; sim: boolean; steps: Record<string, "fait" | "en_cours" | "a_faire"> };

export default async function GuidePage({ searchParams: s }: { searchParams: { ok?: string; error?: string; metier?: string } }) {
  if (!DONNEES_ESSAI) redirect("/");
  const { tr, tx } = getTr();
  const supabase = createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const [{ data, error }, { data: mine }] = user ? await Promise.all([supabase.rpc("guide_mine"), supabase.rpc("space_mine")]) : [{ data: null, error: null }, { data: null }];
  const spaces = mine as { open: string[]; taken: string[] } | null;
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
  const jobs: [string, string, string, string, string][] = [
    ["compagnie", "autocar", "/autocar/compagnie", tr("Compagnie d'autocar", "Coach company"), tr("Quatre départs, deux autocars et des voyageurs vous attendent. Réceptionnez les colis, embarquez les voyageurs, faites partir l'autocar, puis l'arrivée : l'argent est versé et les avis arrivent. Pour vendre au guichet, rechargez d'abord votre Wallet.", "Four departures, two coaches and travellers are waiting for you. Receive the parcels, board the travellers, start the coach, then the arrival: the money is paid and reviews come in. To sell at the desk, top up your Wallet first.")],
    ["chauffeur_vtc", "vtc", "/vtc/chauffeur", tr("Chauffeur VTC", "City ride driver"), tr("Passez en ligne à Cocody : un client vous appelle en une ou deux minutes. Acceptez, dites que vous êtes arrivé, saisissez son code, puis terminez.", "Go online in Cocody: a customer calls you within one or two minutes. Accept, say you have arrived, enter the code, then finish.")],
    ["coursier", "colis", "/colis/coursier", tr("Coursier à moto", "Motorbike courier"), tr("Prenez un colis à collecter à Abidjan, saisissez le code et le poids annoncé : la gare le reçoit ensuite toute seule.", "Take a parcel to collect in Abidjan, enter the code and the declared weight: the station then receives it by itself.")],
    ["chauffeur_fret", "fret", "/fret/chauffeur", tr("Chauffeur de camion", "Truck driver"), tr("Acceptez une mission pour un camion plateau, chargez, puis livrez avec le code du destinataire.", "Accept a job for a flatbed truck, load, then deliver with the recipient's code.")],
    ["loueur", "location", "/location/loueur", tr("Loueur de voiture", "Car owner"), tr("Une voiture d'essai est déjà en ligne. Acceptez la demande, remettez la voiture avec le code, puis confirmez le retour cinq minutes après.", "A test car is already listed. Accept the request, hand over the car with the code, then confirm the return five minutes later.")],
    ["conducteur_covoiturage", "covoiturage", "/covoiturage/conducteur", tr("Conducteur de covoiturage", "Carpool driver"), tr("Publiez un trajet : deux passagers réservent dans les minutes qui suivent. Leur code arrive deux heures avant le départ.", "Publish a trip: two passengers book within the next few minutes. Their code arrives two hours before departure.")],
  ];
  const state = (k: string) => g?.steps[k] ?? "a_faire", done = steps.filter(([k]) => state(k) !== "a_faire").length;
  const only = jobs.some(([r]) => r === s.metier) ? s.metier : "";   // lien envoyé à une compagnie : son métier seul
  const partner = g && g.open && spaces ? (
        <section id="partenaire" className="scroll-mt-4 space-y-3">
          <h2 className="text-xl font-extrabold">{tr("Essayer côté partenaire", "Try the partner side")}</h2>
          <p className="text-sm">{tr("Ouvrez un métier en un clic, avec un véhicule fictif et sans aucun papier. Vous ne servez que des clients fictifs ; leur code arrive dans vos notifications.", "Open a job in one click, with a fictitious vehicle and no paperwork. You only serve fictitious customers; their code arrives in your notifications.")}</p>
          {jobs.filter(([r]) => !only || r === only).map(([role, icon, href, label, text]) => {
            const on = spaces.open.includes(role);
            return (
              <div key={role} className="flex items-start gap-3 rounded-xl bg-white p-4 shadow-sm"><Icon name={icon} /><div className="min-w-0 flex-1 space-y-2"><p className="font-bold">{label}</p><p className="text-sm text-navy/70">{text}</p>
                {spaces.taken.includes(role) ? <p className="text-sm font-semibold">{tr("Vous avez déjà ce métier, ou une demande en cours", "You already have this job, or a request in progress")}. <Link href={href} className="underline">{tr("Ouvrir mon espace", "Open my space")}</Link></p> : (
                  <form action={toggleSpace} className="flex flex-wrap items-center gap-4"><input type="hidden" name="role" value={role} />{only && <input type="hidden" name="metier" value={only} />}
                    {on ? <><Link href={href} className="rounded bg-amber px-4 py-2 font-bold text-navy">{tr("Ouvrir mon espace", "Open my space")}</Link><button name="on" value="non" className="py-2 text-sm font-semibold underline" type="submit">{tr("Fermer cet essai", "Close this test")}</button></> : <button name="on" value="oui" className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Essayer ce métier", "Try this job")}</button>}
                  </form>)}</div></div>);
          })}
          {only && <p><Link href="/essai#partenaire" className="font-semibold underline">{tr("Voir les autres métiers et le guide complet", "See the other jobs and the full guide")}</Link></p>}
        </section>) : null;
  const back = `/essai${only ? `?metier=${only}` : ""}`;
  return (
    <div className="mx-auto max-w-2xl space-y-4">
      <h1 className="text-2xl font-extrabold">{only ? tr("Essayez votre futur espace", "Try your future space") : tr("Guide du testeur", "Tester's guide")}</h1>
      <p>{only ? tr("Tout est fictif : les clients, l'argent et les véhicules. Rien ne vous engage, et vous pouvez fermer l'essai quand vous voulez.", "Everything is fictitious: the customers, the money and the vehicles. Nothing commits you, and you can close the test whenever you like.") : tr("Merci de nous aider. Essayez ces étapes dans l'ordre que vous voulez : comptez 20 minutes, et arrêtez-vous quand vous voulez.", "Thank you for helping us. Try these steps in any order: allow 20 minutes, and stop whenever you like.")}</p>
      {s.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(s.ok)}</p>}
      {(s.error || error) && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{s.error ? tx(s.error) : tr("La liste n'a pas pu être chargée : rechargez la page.", "The list could not be loaded: please reload the page.")}</p>}
      <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("N'envoyez aucun vrai document et choisissez un mot de passe que vous n'utilisez pas ailleurs. Vos essais seront effacés avant l'ouverture.", "Do not send any real document and choose a password you do not use elsewhere. Your tests will be erased before the launch.")}</p>
      {!user && <div className="flex flex-wrap gap-3"><Link href={`/auth/signup?next=${encodeURIComponent(back)}`} className="rounded bg-amber px-4 py-2 font-bold text-navy">{tr("Créer mon compte", "Create my account")}</Link><Link href={`/auth/login?next=${encodeURIComponent(back)}`} className="rounded border border-navy/30 px-4 py-2 font-semibold">{tr("Se connecter", "Sign in")}</Link></div>}
      {only && partner}
      {g && !g.sim && <p className="rounded-xl bg-white p-4 text-sm font-semibold shadow-sm">{tr("Les partenaires fictifs sont en pause : vos demandes attendent une vraie personne.", "The fictitious partners are paused: your requests wait for a real person.")}</p>}
      {!only && g && g.open && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Identité d'essai", "Test identity")}</h2>
          {g.identity !== "aucune" ? <p className="font-semibold text-green-700">✓ {g.identity === "essai" ? tr("Active : vous pouvez louer une voiture fictive et retirer de l'argent fictif.", "Active: you can rent a fictitious car and withdraw fictitious money.") : tr("Inutile pour vous : votre identité est déjà vérifiée.", "Not needed: your identity is already verified.")}</p> : <>
            <p>{tr("Louer une voiture et retirer de l'argent demandent normalement une pièce d'identité. Pour l'essai, un bouton suffit.", "Renting a car and withdrawing money normally require an ID. For the test, one button is enough.")}</p>
            <form action={testIdentity}><button className="rounded bg-navy px-4 py-3 font-bold text-white" type="submit">{tr("Activer mon identité d'essai", "Turn on my test identity")}</button></form></>}
        </section>)}
      {!only && g && <div><p className="text-sm font-bold">{done} / {steps.length} {tr("étapes essayées", "steps tried")}</p><div className="mt-1 h-2 rounded bg-navy/10" aria-hidden><div className="h-2 rounded bg-green-700" style={{ width: `${(done * 100) / steps.length}%` }} /></div></div>}
      {!only && <ol className="space-y-3">
        {steps.map(([k, icon, href, label, text]) => (
          <li key={k}><Link href={href} className="flex items-start gap-3 rounded-xl bg-white p-4 shadow-sm hover:ring-2 hover:ring-amber"><Icon name={icon} /><span className="min-w-0 flex-1"><span className="block font-bold">{label}</span><span className="block text-sm text-navy/70">{text}</span>
            {state(k) !== "a_faire" && <span className="mt-1 block text-sm font-semibold text-green-700">{state(k) === "fait" ? `✓ ${tr("Fait", "Done")}` : `… ${tr("Commencé : la suite se fait toute seule", "Started: the rest happens by itself")}`}</span>}</span></Link></li>))}
      </ol>}
      {!only && partner}
    </div>
  );
}
