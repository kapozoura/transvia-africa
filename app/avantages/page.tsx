import type { Metadata } from "next";
import Link from "next/link";
import { headers } from "next/headers";
import { offerText, type Offer } from "@/lib/avantages";
import { num } from "@/lib/fret";
import { fcfa, fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { addSponsor, convertPoints } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Mes avantages — Transvia Africa" };
type Mine = { points: number; year_points: number; level: string; rate: number; points_on: boolean; ref_on: boolean; ref_sponsor: number; ref_friend: number; ref_min: number; ref_month_max: number; code: string | null; has_phone: boolean; sponsor: string | null; sponsor_paid: boolean | null; can_sponsor: boolean; friends: number; friends_paid: number;
  moves: { label: string; amount: number; at: string }[]; codes: Offer[] };
const LEVELS: [string, string, number, number][] = [["bronze", "Bronze", 0, 100], ["argent", "Argent", 2000, 125], ["or", "Or", 5000, 150]];
const card = "space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm";

export default async function AdvantagesPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { data, error } = await createClient().rpc("adv_my");
  const m = data as Mine | null;
  if (!m) return <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{error ? "Vos avantages n'ont pas pu être chargés : rechargez la page." : ""}</p>;
  const at = LEVELS.findIndex(([k]) => k === m.level);
  const next = LEVELS[at + 1];
  const whole = Math.floor(m.points / 100) * 100;
  const link = `https://${headers().get("host")}/i/${m.code}`;
  const share = `Rejoins-moi sur Transvia Africa : autocar, covoiturage, VTC, colis. Avec mon lien, tu reçois ${fcfa(m.ref_friend)} après tes premiers achats. ${link}`;
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">Mes avantages</h1>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}

      <section className={card}>
        <div className="flex flex-wrap items-center justify-between gap-2"><h2 className="text-base font-bold">Mes points</h2><span className="rounded bg-navy px-3 py-1 font-bold text-white">Niveau {LEVELS[at][1]}</span></div>
        <p className="text-3xl font-extrabold">{num(m.points)} <span className="text-base font-semibold">points</span></p>
        {next && (
          <div><div className="h-2 overflow-hidden rounded bg-sand" role="progressbar" aria-label={`Vers le niveau ${next[1]}`} aria-valuemin={0} aria-valuemax={next[2]} aria-valuenow={Math.min(m.year_points, next[2])}><div className="h-full bg-amber" style={{ width: `${Math.min((m.year_points / next[2]) * 100, 100)}%` }} /></div>
            <p className="mt-1">Encore {num(next[2] - m.year_points)} points gagnés sur 12 mois pour le niveau {next[1]}.</p></div>
        )}
        {!m.points_on ? <p className="font-semibold">La conversion des points est en pause pour le moment. Vos points sont gardés.</p> : whole >= 500 ? (
          <form action={convertPoints} className="flex flex-wrap items-center gap-2"><label>Convertir <input name="points" type="number" required min={500} max={whole} step={100} defaultValue={whole} className="w-28 rounded border px-2 py-2" /> points</label><button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Ajouter à mon Wallet</button><span className="text-navy/70">{num(whole)} points = {fcfa((whole / 100) * m.rate)}</span></form>
        ) : <p>Vous pouvez convertir vos points à partir de 500.</p>}
        <div className="overflow-x-auto"><table className="w-full"><thead className="text-left text-xs text-navy/70"><tr><th scope="col" className="py-1">Niveau</th><th scope="col">Points sur 12 mois</th><th scope="col">500 points valent</th></tr></thead>
          <tbody>{LEVELS.map(([k, l, min, rate]) => <tr key={k} className={`border-t ${k === m.level ? "bg-sand font-bold" : ""}`}><th scope="row" className="py-1 text-left">{l}</th><td>{min ? `${num(min)} et plus` : "Dès l'inscription"}</td><td>{fcfa(rate * 5)}</td></tr>)}</tbody></table></div>
        <p className="text-xs text-navy/60">1 point pour 100 FCFA dépensés, quand le trajet, l&apos;envoi ou la location est terminé. Ce qui est remboursé, offert ou payé par une entreprise ne donne pas de points.</p>
      </section>

      <section className={card}>
        <h2 className="text-base font-bold">Inviter un proche</h2>
        {!m.ref_on ? <p>Le parrainage est en pause pour le moment.</p> : m.code ? (
          <>
            <p>Votre proche s&apos;inscrit avec votre lien. Quand il a dépensé {fcfa(m.ref_min)}, vous recevez <b>{fcfa(m.ref_sponsor)}</b> et lui <b>{fcfa(m.ref_friend)}</b>.</p>
            <p>Votre code : <b className="select-all text-lg tracking-wider">{m.code}</b><br />Votre lien : <span className="select-all break-all font-semibold">{link}</span></p>
            <a href={`https://wa.me/?text=${encodeURIComponent(share)}`} target="_blank" rel="noreferrer" className="inline-block rounded bg-green-600 px-4 py-2 font-bold text-white">Envoyer par WhatsApp</a>
            <p>{num(m.friends)} proche(s) inscrit(s), {num(m.friends_paid)} bonus reçu(s).</p>
            <p className="text-xs text-navy/60">{m.ref_month_max} bonus par mois au plus. Le proche doit avoir son propre numéro de téléphone dans son compte.</p>
          </>
        ) : <p>L&apos;équipe Transvia ne participe pas au parrainage.</p>}
        {m.sponsor && <p className="border-t pt-3">Votre parrain : <b>{m.sponsor}</b>. {m.sponsor_paid ? "Bonus reçu." : <>Bonus après {fcfa(m.ref_min)} d&apos;achats terminés.{!m.has_phone && <> Ajoutez votre téléphone dans <Link href="/compte" className="font-semibold underline">Mon compte</Link> pour le recevoir.</>}</>}</p>}
        {m.can_sponsor && m.ref_on && <form action={addSponsor} className="flex flex-wrap items-center gap-2 border-t pt-3"><label>Un proche vous a invité ? <input name="code" required maxLength={20} placeholder="Son code" className="ml-1 w-40 rounded border px-2 py-2 uppercase" /></label><button className="rounded border px-3 py-2 font-bold" type="submit">Ajouter</button></form>}
      </section>

      <section className={card}>
        <h2 className="text-base font-bold">Codes promo du moment</h2>
        {m.codes.length === 0 && <p className="text-navy/60">Aucun code pour le moment. Si vous en avez reçu un, écrivez-le au moment de réserver.</p>}
        {m.codes.map((c) => <p key={c.code} className="border-t pt-2"><b className="select-all text-base tracking-wider">{c.code}</b> · {c.name}<br />{offerText(c)}</p>)}
      </section>

      {m.moves.length > 0 && (
        <section className={card}><h2 className="text-base font-bold">Ce que Transvia vous a offert</h2>
          {m.moves.map((x, i) => <p key={i} className="flex justify-between gap-3 border-t pt-2"><span>{x.label}<span className="block text-navy/60">{fmtDate(x.at)}</span></span><b className="whitespace-nowrap tabular-nums">{x.amount > 0 ? "+" : ""}{fcfa(x.amount)}</b></p>)}</section>
      )}
    </div>
  );
}
