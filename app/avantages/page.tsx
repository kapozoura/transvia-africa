import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import { headers } from "next/headers";
import { offerText, type Offer } from "@/lib/avantages";
import { num } from "@/lib/fret";
import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { addSponsor, convertPoints } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Mes avantages — Transvia Africa" };
type Mine = { points: number; year_points: number; level: string; rate: number; points_on: boolean; ref_on: boolean; ref_sponsor: number; ref_friend: number; ref_min: number; ref_month_max: number; code: string | null; has_phone: boolean; sponsor: string | null; sponsor_paid: boolean | null; can_sponsor: boolean; friends: number; friends_paid: number;
  moves: { label: string; amount: number; at: string }[]; codes: Offer[] };
const LEVELS: [string, string, number, number][] = [["bronze", "Bronze", 0, 100], ["argent", "Argent", 2000, 125], ["or", "Or", 5000, 150]];
const card = "space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm";

export default async function AdvantagesPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { en, tr, tx, fmtDate } = getTr();
  const { data, error } = await createClient().rpc("adv_my");
  const m = data as Mine | null;
  if (!m) return <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{error ? tr("Vos avantages n'ont pas pu être chargés : rechargez la page.", "Your rewards could not be loaded: reload the page.") : ""}</p>;
  const at = LEVELS.findIndex(([k]) => k === m.level);
  const next = LEVELS[at + 1];
  const whole = Math.floor(m.points / 100) * 100;
  const link = `https://${headers().get("host")}/i/${m.code}`;
  const share = `${tr("Rejoins-moi sur Transvia Africa : autocar, covoiturage, VTC, colis. Avec mon lien, tu reçois", "Join me on Transvia Africa: coach, carpooling, VTC, parcels. With my link, you get")} ${fcfa(m.ref_friend)} ${tr("après tes premiers achats.", "after your first purchases.")} ${link}`;
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Mes avantages", "My rewards")}</h1>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}

      <section className={card}>
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-base font-bold">{tr("Mes points", "My points")}</h2><span className="rounded bg-navy px-3 py-1 font-bold text-white">{tr("Niveau", "Level")} {tx(LEVELS[at][1])}</span></div>
        <p className="text-3xl font-extrabold">{num(m.points)} <span className="text-base font-semibold">points</span></p>
        {next && (
          <div><div className="h-2 overflow-hidden rounded bg-sand" role="progressbar" aria-label={`${tr("Vers le niveau", "Towards the level")} ${tx(next[1])}`} aria-valuemin={0} aria-valuemax={next[2]} aria-valuenow={Math.min(m.year_points, next[2])}><div className="h-full bg-amber" style={{ width: `${Math.min((m.year_points / next[2]) * 100, 100)}%` }} /></div>
            <p className="mt-1">{tr("Encore", "Another")} {num(next[2] - m.year_points)} {tr("points gagnés sur 12 mois pour le niveau", "points earned over 12 months for the level")} {tx(next[1])}.</p></div>
        )}
        {!m.points_on ? <p className="font-semibold">{tr("La conversion des points est en pause pour le moment. Vos points sont gardés.", "Converting points is paused for now. Your points are kept.")}</p> : whole >= 500 ? (
          <form action={convertPoints} className="flex flex-wrap items-center gap-2"><label>{tr("Convertir", "Convert")} <input name="points" type="number" required min={500} max={whole} step={100} defaultValue={whole} className="w-28 rounded border px-2 py-2" /> points</label><button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Ajouter à mon Wallet", "Add to my Wallet")}</button><span className="text-navy/70">{num(whole)} points = {fcfa((whole / 100) * m.rate)}</span></form>
        ) : <p>{tr("Vous pouvez convertir vos points à partir de 500.", "You can convert your points from 500.")}</p>}
        <div className="overflow-x-auto"><table className="w-full"><thead className="text-left text-xs text-navy/70"><tr><th scope="col" className="py-1">{tr("Niveau", "Level")}</th><th scope="col">{tr("Points sur 12 mois", "Points over 12 months")}</th><th scope="col">{tr("500 points valent", "500 points are worth")}</th></tr></thead>
          <tbody>{LEVELS.map(([k, l, min, rate]) => <tr key={k} className={`border-t ${k === m.level ? "bg-sand font-bold" : ""}`}><th scope="row" className="py-1 text-left">{tx(l)}</th><td>{min ? `${num(min)} ${tr("et plus", "and more")}` : tr("Dès l'inscription", "As soon as you sign up")}</td><td>{fcfa(rate * 5)}</td></tr>)}</tbody></table></div>
        <p className="text-xs text-navy/60">{tr("1 point pour 100 FCFA dépensés, quand le trajet, l'envoi ou la location est terminé. Ce qui est remboursé, offert ou payé par une entreprise ne donne pas de points.", "1 point per 100 FCFA spent, once the trip, shipment or rental is completed. Anything refunded, given or paid by a company earns no points.")}</p>
      </section>

      <section className={card}>
        <h2 className="text-base font-bold">{tr("Inviter un proche", "Invite someone")}</h2>
        {!m.ref_on ? <p>{tr("Le parrainage est en pause pour le moment.", "Referrals are paused for now.")}</p> : m.code ? (
          <>
            <p>{tr("Votre proche s'inscrit avec votre lien. Quand il a dépensé", "They sign up with your link. Once they have spent")} {fcfa(m.ref_min)}{tr(", vous recevez", ", you receive")} <b>{fcfa(m.ref_sponsor)}</b> {tr("et lui", "and they receive")} <b>{fcfa(m.ref_friend)}</b>.</p>
            <p>{tr("Votre code :", "Your code:")} <b className="select-all text-lg tracking-wider">{m.code}</b><br />{tr("Votre lien :", "Your link:")} <span className="select-all break-all font-semibold">{link}</span></p>
            <a href={`https://wa.me/?text=${encodeURIComponent(share)}`} target="_blank" rel="noreferrer" className="inline-block rounded bg-green-600 px-4 py-2 font-bold text-white">{tr("Envoyer par WhatsApp", "Send by WhatsApp")}</a>
            <p>{num(m.friends)} {tr("proche(s) inscrit(s),", "person(s) signed up,")} {num(m.friends_paid)} {tr("bonus reçu(s).", "bonus(es) received.")}</p>
            <p className="text-xs text-navy/60">{m.ref_month_max} {tr("bonus par mois au plus. Le proche doit avoir son propre numéro de téléphone dans son compte.", "bonuses per month at most. The person must have their own phone number in their account.")}</p>
          </>
        ) : <p>{tr("L'équipe Transvia ne participe pas au parrainage.", "The Transvia team does not take part in referrals.")}</p>}
        {m.sponsor && <p className="border-t pt-3">{tr("Votre parrain :", "Your referrer:")} <b>{m.sponsor}</b>. {m.sponsor_paid ? tr("Bonus reçu.", "Bonus received.") : <>{tr("Bonus après", "Bonus after")} {fcfa(m.ref_min)} {tr("d'achats terminés.", "of completed purchases.")}{!m.has_phone && <> {tr("Ajoutez votre téléphone dans", "Add your phone number in")} <Link href="/compte" className="font-semibold underline">{tr("Mon compte", "My account")}</Link> {tr("pour le recevoir.", "to receive it.")}</>}</>}</p>}
        {m.can_sponsor && m.ref_on && <form action={addSponsor} className="flex flex-wrap items-center gap-2 border-t pt-3"><label>{tr("Un proche vous a invité ?", "Did someone invite you?")} <input name="code" required maxLength={20} placeholder={tr("Son code", "Their code")} className="ml-1 w-40 rounded border px-2 py-2 uppercase" /></label><button className="rounded border px-3 py-2 font-bold" type="submit">{tr("Ajouter", "Add")}</button></form>}
      </section>

      <section className={card}>
        <h2 className="text-base font-bold">{tr("Codes promo du moment", "Current promo codes")}</h2>
        {m.codes.length === 0 && <p className="text-navy/60">{tr("Aucun code pour le moment. Si vous en avez reçu un, écrivez-le au moment de réserver.", "No code for now. If you received one, enter it when booking.")}</p>}
        {m.codes.map((c) => <p key={c.code} className="border-t pt-2"><b className="select-all text-base tracking-wider">{c.code}</b> · {c.name}<br />{offerText(c, en)}</p>)}
      </section>

      {m.moves.length > 0 && (
        <section className={card}><h2 className="text-base font-bold">{tr("Ce que Transvia vous a offert", "What Transvia has given you")}</h2>
          {m.moves.map((x, i) => <p key={i} className="flex justify-between gap-3 border-t pt-2"><span>{x.label}<span className="block text-navy/60">{fmtDate(x.at)}</span></span><b className="whitespace-nowrap tabular-nums">{x.amount > 0 ? "+" : ""}{fcfa(x.amount)}</b></p>)}</section>
      )}
    </div>
  );
}
