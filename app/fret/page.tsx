import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import FretNav from "@/components/FretNav";
import { ClaimForm, RateForm } from "@/components/FretParts";
import { frError } from "@/lib/errors";
import { num, starsText, type Company, type Offer, type Shipment } from "@/lib/fret";
import { CITIES, FRET_CARGO_LABELS, FRET_CLAIM_LABELS, FRET_CLAIM_STATUS, FRET_STATUS_LABELS, FRET_TRUCK_LABELS, dayPlus, fcfa, fmtDay } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { cancelMission, chooseOffer, createMission } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Fret — Transvia Africa" };

type SP = { from?: string; to?: string; weight?: string; truck?: string; ok?: string; error?: string };
type Claim = { id: string; ref: string; mission_ref: string; trip: string; kind: string; status: string; refund_fcfa: number; decision_note: string | null };

export default async function FretPage({ searchParams }: { searchParams: SP }) {
  const supabase = createClient();
  await supabase.rpc("fret_sweep");
  const from = searchParams.from ?? "Abidjan";
  const to = searchParams.to ?? "Bouaké";
  const weight = Number(searchParams.weight ?? 5000);
  const truck = searchParams.truck ?? "semi";
  const [{ data: q, error: qErr }, list, companies, claims] = await Promise.all([
    supabase.rpc("fret_quote", { p_origin: from, p_destination: to, p_weight: weight, p_type: truck }),
    supabase.rpc("fret_shipments").then((r) => (r.data ?? []) as Shipment[]),
    supabase.rpc("fret_my_companies").then((r) => ((r.data ?? []) as Company[]).filter((c) => c.status === "actif")),
    supabase.rpc("fret_my_claims").then((r) => (r.data ?? []) as Claim[]),
  ]);
  const quote = (Array.isArray(q) ? q[0] : q) as { km: number; price_fcfa: number } | null;
  const [offers, photos] = await Promise.all([
    Promise.all(list.filter((m) => m.status === "disponible" && m.offers > 0).map(async (m) => [m.id, ((await supabase.rpc("fret_offer_list", { p_mission: m.id })).data ?? []) as Offer[]] as const)).then((x) => new Map(x)),
    Promise.all(list.filter((m) => m.carrier && m.status !== "annulee").map(async (m) => [m.id, ((await supabase.rpc("fret_photo_list", { p_mission: m.id })).data ?? []) as Photo[]] as const)).then((x) => new Map(x)),
  ]);
  const active = (m: Shipment) => ["disponible", "acceptee", "en_cours"].includes(m.status);
  return (
    <div className="space-y-5">
      {list.some(active) && <AutoRefresh seconds={20} />}
      <h1 className="text-2xl font-extrabold">Fret — marchandises (500 kg et plus)</h1>
      <FretNav current="/fret" ok={searchParams.ok} error={searchParams.error} />

      <form className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">1. Trajet et type de camion</h2>
        <div className="flex flex-wrap gap-2">
          <select name="from" aria-label="Départ" defaultValue={from} className="rounded border px-2 py-2">{CITIES.map((c) => <option key={c}>{c}</option>)}</select>
          <select name="to" aria-label="Arrivée" defaultValue={to} className="rounded border px-2 py-2">{CITIES.map((c) => <option key={c}>{c}</option>)}</select>
          <input name="weight" type="number" min={500} max={60000} step={100} defaultValue={weight} className="w-28 rounded border px-2 py-2" aria-label="Poids en kg" /> <span className="self-center text-sm">kg</span>
          <select name="truck" aria-label="Type de camion" defaultValue={truck} className="rounded border px-2 py-2">{Object.entries(FRET_TRUCK_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Calculer le prix</button>
        </div>
        {quote ? <p className="text-sm">{quote.km} km · prix du transport : <b>{fcfa(quote.price_fcfa)}</b></p> : <p className="text-sm font-semibold text-red-700">{qErr ? frError(qErr) : ""}</p>}
      </form>

      {quote && (
        <form action={createMission} className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">2. Détails et publication</h2>
          <input type="hidden" name="origin" value={from} /><input type="hidden" name="destination" value={to} />
          <input type="hidden" name="weight" value={weight} /><input type="hidden" name="truck_type" value={truck} />
          <div className="grid gap-2 sm:grid-cols-2">
            <input name="pickup_address" required minLength={3} aria-label="Adresse d'enlèvement" placeholder="Adresse d'enlèvement" className="rounded border px-3 py-2" />
            <input name="delivery_address" required minLength={3} aria-label="Adresse de livraison" placeholder="Adresse de livraison" className="rounded border px-3 py-2" />
            <label>Enlèvement le <input name="pickup_date" type="date" required min={dayPlus(0)} max={dayPlus(90)} className="ml-1 rounded border px-3 py-2" /></label>
            <select name="cargo" aria-label="Type de marchandise" className="rounded border px-3 py-2">{Object.entries(FRET_CARGO_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
            <input name="description" required minLength={3} aria-label="Nature de la marchandise" placeholder="Nature de la marchandise" className="rounded border px-3 py-2" />
            <input name="volume" required inputMode="decimal" aria-label="Volume en m³" placeholder="Volume estimé (m³)" className="rounded border px-3 py-2" />
            <input name="recipient_name" required aria-label="Nom du destinataire" placeholder="Nom du destinataire" className="rounded border px-3 py-2" />
            <input name="recipient_phone" required type="tel" aria-label="Téléphone du destinataire" placeholder="Téléphone du destinataire (10 chiffres)" className="rounded border px-3 py-2" />
          </div>
          {companies.length > 0 && (
            <label className="block">Payé par <select name="company" className="ml-1 rounded border px-2 py-2"><option value="">Mon Wallet personnel</option>{companies.map((c) => <option key={c.id} value={c.id}>{c.name}{c.mine ? "" : ` (reste ${fcfa(Math.max(Number(c.cap_fcfa) - Number(c.spent_fcfa), 0))} ce mois)`}</option>)}</select></label>
          )}
          <fieldset className="space-y-1">
            <legend className="font-semibold">Comment choisir le transporteur ?</legend>
            <label className="block"><input type="radio" name="mode" value="fixe" defaultChecked className="mr-2" />Prix fixe, {fcfa(quote.price_fcfa)} payés maintenant : le premier transporteur disponible prend la mission.</label>
            <label className="block"><input type="radio" name="mode" value="offres" className="mr-2" />Comparer des offres : les transporteurs proposent leur prix (jusqu&apos;à 30 % en plus ou en moins). Vous payez en choisissant.</label>
          </fieldset>
          <button className="rounded bg-amber px-5 py-2 font-bold text-navy" type="submit">Publier la demande</button>
          <p className="text-xs text-navy/60">L&apos;argent est gardé par Transvia et versé au transporteur à la livraison, contre le code de votre destinataire. Annulation gratuite tant que personne n&apos;a accepté, puis 10 % de frais. Si le transporteur manque la date, vous êtes remboursé.</p>
        </form>
      )}

      <section className="space-y-3">
        <h2 className="font-bold">Mes expéditions</h2>
        {list.length === 0 && <p className="text-sm text-navy/60">Aucune expédition.</p>}
        {list.map((m) => (
          <div key={m.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <p className="text-base font-bold">{m.origin} → {m.destination} <span className="text-sm font-normal">· {m.description}</span></p>
              <Link href={`/suivi?ref=${m.ref}`} className="rounded bg-navy px-2 py-1 text-xs font-bold text-white">{m.ref}</Link>
            </div>
            <p className="text-navy/70">Enlèvement le {fmtDay(m.pickup_date)} · {FRET_TRUCK_LABELS[m.truck_type]} · {num(m.weight_kg)} kg · {m.paid ? fcfa(m.price_fcfa) : `prix indicatif ${fcfa(m.price_fcfa)}, rien payé`} · pour {m.recipient_name}{m.company ? ` · ${m.company}` : ""}{m.by_name ? ` · demandé par ${m.by_name}` : ""}</p>
            <p className="font-bold">{m.status === "disponible" && m.offers_mode ? "En attente de votre choix" : FRET_STATUS_LABELS[m.status]}{m.refunded_fcfa > 0 ? ` · remboursé ${fcfa(m.refunded_fcfa)}` : ""}{m.end_reason === "manquee" ? " · le transporteur n'est pas venu" : ""}</p>
            {m.late && <p className="font-semibold text-red-700">Le transporteur a dépassé la date d&apos;enlèvement : appelez-le, ou annulez sans frais. Sans enlèvement, vous serez remboursé 3 jours après la date.</p>}
            {m.carrier && <p>Transporteur : <b>{m.carrier}</b> · {m.truck}{m.driver ? <> · chauffeur {m.driver}{m.driver_phone ? <> (<a href={`tel:${m.driver_phone}`} className="underline">{m.driver_phone}</a>)</> : ""}</> : ""}</p>}
            {m.status === "disponible" && m.offers_mode && m.offers === 0 && <p>Aucune offre pour l&apos;instant.</p>}
            {(offers.get(m.id) ?? []).map((o) => (
              <form key={o.id} action={chooseOffer} className="flex flex-wrap items-center justify-between gap-2 rounded bg-sand p-3">
                <input type="hidden" name="offer" value={o.id} />
                <div><p><b className="text-base">{fcfa(o.price_fcfa)}</b> · {o.carrier}{o.fleet ? " (entreprise)" : ""} · {starsText(o.stars, o.ratings)}</p>
                  <p>{o.truck} · {o.delivered} livraison(s) sur Transvia{o.dropped > 0 ? ` · ${o.dropped} désistement(s) en 6 mois` : ""}</p>{o.note && <p className="text-navy/70">« {o.note} »</p>}</div>
                <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Choisir et payer</button>
              </form>
            ))}
            {m.otp && <p className="rounded bg-amber/20 p-2">Code de livraison à donner à {m.recipient_name} : <b className="text-lg tracking-widest">{m.otp}</b><br />Il se donne seulement quand la marchandise est reçue.</p>}
            {photos.has(m.id) && <ColisPhotos service="fret" parcelId={m.id} photos={photos.get(m.id)!} />}
            {m.held && <p className="font-semibold">L&apos;argent reste gardé jusqu&apos;à la décision sur votre litige.</p>}
            {m.status === "livree" && (m.rated ? <p>Votre note : {m.rated} ★</p> : <RateForm mission={m.id} from="/fret" who="le transporteur" />)}
            {m.claim_open ? <p className="font-semibold">Votre litige est en cours d&apos;examen.</p> : m.can_claim && <ClaimForm mission={m.id} from="/fret" />}
            {m.refund_now !== null && (
              <form action={cancelMission} className="flex flex-wrap items-center gap-2"><input type="hidden" name="mission" value={m.id} />
                <button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">Annuler</button>
                <span className="text-xs text-navy/60">{!m.paid ? "Gratuit" : m.refund_now === m.price_fcfa ? "Remboursement total" : `Remboursement de ${fcfa(m.refund_now)} (10 % de frais)`}</span></form>
            )}
          </div>
        ))}
      </section>
      {claims.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">Mes litiges</h2>
          {claims.map((c) => <p key={c.id} className="border-t pt-2"><b>{c.ref}</b> · {c.trip} ({c.mission_ref}) · {FRET_CLAIM_LABELS[c.kind]} · <b>{FRET_CLAIM_STATUS[c.status]}</b>{c.refund_fcfa > 0 ? ` · ${fcfa(c.refund_fcfa)} remboursés au client` : ""}{c.decision_note ? <><br />{c.decision_note}</> : ""}</p>)}
        </section>
      )}
    </div>
  );
}
