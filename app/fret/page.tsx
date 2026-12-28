import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import FavPick from "@/components/FavPick";
import RideLive from "@/components/RideLive";
import { VILLES } from "@/lib/carte";
import PinField from "@/components/PinField";
import PayBy from "@/components/PayBy";
import FretNav from "@/components/FretNav";
import { ClaimForm, RateForm } from "@/components/FretParts";
import { frError } from "@/lib/errors";
import { num, type Offer, type Shipment } from "@/lib/fret";
import { FRET_CARGO_LABELS, FRET_CLAIM_LABELS, FRET_CLAIM_STATUS, FRET_STATUS_LABELS, FRET_TRUCK_LABELS, dayPlus } from "@/lib/roles";
import { getFavorites } from "@/lib/favoris";
import { createClient } from "@/lib/supabase/server";
import { cancelMission, chooseOffer, createMission } from "./actions";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Fret — Transvia Africa" };

type SP = { from?: string; to?: string; weight?: string; truck?: string; ok?: string; error?: string };
type Claim = { id: string; ref: string; mission_ref: string; trip: string; kind: string; status: string; refund_fcfa: number; decision_note: string | null };

export default async function FretPage({ searchParams }: { searchParams: SP }) {
  const { tr, tx, fmtDay, starsText, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  await supabase.rpc("fret_sweep");
  const from = searchParams.from ?? "Abidjan";
  const to = searchParams.to ?? "Bouaké";
  const weight = Number(searchParams.weight ?? 5000);
  const truck = searchParams.truck ?? "semi";
  const [{ data: q, error: qErr }, list, claims] = await Promise.all([
    supabase.rpc("fret_quote", { p_origin: from, p_destination: to, p_weight: weight, p_type: truck }),
    supabase.rpc("fret_shipments").then((r) => (r.data ?? []) as Shipment[]),
    supabase.rpc("fret_my_claims").then((r) => (r.data ?? []) as Claim[]),
  ]);
  const quote = (Array.isArray(q) ? q[0] : q) as { km: number; price_fcfa: number } | null;
  const [offers, photos] = await Promise.all([
    Promise.all(list.filter((m) => m.status === "disponible" && m.offers > 0).map(async (m) => [m.id, ((await supabase.rpc("fret_offer_list", { p_mission: m.id })).data ?? []) as Offer[]] as const)).then((x) => new Map(x)),
    Promise.all(list.filter((m) => m.carrier && m.status !== "annulee").map(async (m) => [m.id, ((await supabase.rpc("fret_photo_list", { p_mission: m.id })).data ?? []) as Photo[]] as const)).then((x) => new Map(x)),
  ]);
  const people = (await getFavorites()).filter((f) => f.kind === "personne");
  const active = (m: Shipment) => ["disponible", "acceptee", "en_cours"].includes(m.status);
  return (
    <div className="space-y-5">
      {list.some(active) && <AutoRefresh seconds={20} />}
      <h1 className="text-2xl font-extrabold">{tr("Fret — marchandises (500 kg et plus)", "Freight: goods of 500 kg and more")}</h1>
      <FretNav current="/fret" ok={searchParams.ok} error={searchParams.error} />

      <form className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("1. Trajet et type de camion", "1. Route and type of truck")}</h2>
        <div className="flex flex-wrap gap-2">
          <select name="from" aria-label={tr("Départ", "From")} defaultValue={from} className="rounded border px-2 py-2"><CityOptions places={places} /></select>
          <select name="to" aria-label={tr("Arrivée", "To")} defaultValue={to} className="rounded border px-2 py-2"><CityOptions places={places} /></select>
          <input name="weight" type="number" min={500} max={60000} step={100} defaultValue={weight} className="w-28 rounded border px-2 py-2" aria-label={tr("Poids en kg", "Weight in kg")} /> <span className="self-center text-sm">kg</span>
          <select name="truck" aria-label={tr("Type de camion", "Type of truck")} defaultValue={truck} className="rounded border px-2 py-2">{Object.entries(FRET_TRUCK_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Calculer le prix", "Calculate the price")}</button>
        </div>
        {quote ? <p className="text-sm">{quote.km} {tr("km · prix du transport :", "km · transport price:")} <b>{fcfa(quote.price_fcfa)}</b></p> : <p className="text-sm font-semibold text-red-700">{qErr ? tx(frError(qErr)) : ""}</p>}
      </form>

      {quote && (
        <form action={createMission} className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("2. Détails et publication", "2. Details and publication")}</h2>
          <input type="hidden" name="origin" value={from} /><input type="hidden" name="destination" value={to} />
          <input type="hidden" name="weight" value={weight} /><input type="hidden" name="truck_type" value={truck} />
          <div className="grid gap-2 sm:grid-cols-2">
            <input name="pickup_address" required minLength={3} aria-label={tr("Adresse d'enlèvement", "Pick-up address")} placeholder={tr("Adresse d'enlèvement", "Pick-up address")} className="rounded border px-3 py-2" />
            <input name="delivery_address" required minLength={3} aria-label={tr("Adresse de livraison", "Delivery address")} placeholder={tr("Adresse de livraison", "Delivery address")} className="rounded border px-3 py-2" />
            <label>{tr("Enlèvement le", "Pick-up on")} <input name="pickup_date" type="date" required min={dayPlus(0)} max={dayPlus(90)} className="ms-1 rounded border px-3 py-2" /></label>
            <select name="cargo" aria-label={tr("Type de marchandise", "Type of goods")} className="rounded border px-3 py-2">{Object.entries(FRET_CARGO_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
            <input name="description" required minLength={3} aria-label={tr("Nature de la marchandise", "Description of the goods")} placeholder={tr("Nature de la marchandise", "Description of the goods")} className="rounded border px-3 py-2" />
            <input name="volume" required inputMode="decimal" aria-label={tr("Volume en m³", "Volume in m³")} placeholder={tr("Volume estimé (m³)", "Estimated volume (m³)")} className="rounded border px-3 py-2" />
            {people.length > 0 && <div className="sm:col-span-2"><FavPick label={tr("Destinataire favori", "Favourite recipient")} items={people.map((p) => ({ id: p.id, label: p.name, values: { recipient_name: p.name, recipient_phone: p.phone ?? "" } }))} /></div>}
            <input name="recipient_name" required aria-label={tr("Nom du destinataire", "Recipient's name")} placeholder={tr("Nom du destinataire", "Recipient's name")} className="rounded border px-3 py-2" />
            <input name="recipient_phone" required type="tel" aria-label={tr("Téléphone du destinataire", "Recipient's phone")} placeholder={tr("Téléphone du destinataire (10 chiffres)", "Recipient's phone (10 digits)")} className="rounded border px-3 py-2" />
          </div>
          <PayBy service="fret" reason={false} />
          <fieldset className="space-y-1">
            <legend className="font-semibold">{tr("Comment choisir le transporteur ?", "How do you want to choose the carrier?")}</legend>
            <label className="block"><input type="radio" name="mode" value="fixe" defaultChecked className="me-2" />{tr("Prix fixe,", "Fixed price,")} {fcfa(quote.price_fcfa)} {tr("payés maintenant : le premier transporteur disponible prend la mission.", "paid now: the first available carrier takes the job.")}</label>
            <label className="block"><input type="radio" name="mode" value="offres" className="me-2" />{tr("Comparer des offres : les transporteurs proposent leur prix (jusqu'à 30 % en plus ou en moins). Vous payez en choisissant.", "Compare offers: carriers propose their price (up to 30% more or less). You pay when you choose.")}</label>
          </fieldset>
          <button className="rounded bg-amber px-5 py-2 font-bold text-navy" type="submit">{tr("Publier la demande", "Publish the request")}</button>
          <p className="text-xs text-navy/70">{tr("L'argent est gardé par Transvia et versé au transporteur à la livraison, contre le code de votre destinataire. Annulation gratuite tant que personne n'a accepté, puis 10 % de frais. Si le transporteur manque la date, vous êtes remboursé.", "The money is held by Transvia and paid to the carrier on delivery, against your recipient's code. Free cancellation until someone accepts, then a 10% fee. If the carrier misses the date, you are refunded.")}</p>
        </form>
      )}

      <section className="space-y-3">
        <h2 className="font-bold">{tr("Mes expéditions", "My shipments")}</h2>
        {list.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune expédition.", "No shipment.")}</p>}
        {list.map((m) => (
          <div key={m.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <p className="text-base font-bold">{m.origin} → {m.destination} <span className="text-sm font-normal">· {m.description}</span></p>
              <Link href={`/suivi?ref=${m.ref}`} className="rounded bg-navy px-2 py-1 text-xs font-bold text-white">{m.ref}</Link>
            </div>
            <p className="text-navy/70">{tr("Enlèvement le", "Pick-up on")} {fmtDay(m.pickup_date)} · {tx(FRET_TRUCK_LABELS[m.truck_type])} · {num(m.weight_kg)} kg · {m.paid ? fcfa(m.price_fcfa) : `${tr("prix indicatif", "indicative price")} ${fcfa(m.price_fcfa)}${tr(", rien payé", ", nothing paid")}`} {tr("· pour", "· for")} {m.recipient_name}{m.company ? ` · ${m.company}` : ""}{m.by_name ? ` ${tr("· demandé par", "· requested by")} ${m.by_name}` : ""}</p>
            <p className="font-bold">{m.status === "disponible" && m.offers_mode ? tr("En attente de votre choix", "Waiting for your choice") : tx(FRET_STATUS_LABELS[m.status])}{m.refunded_fcfa > 0 ? ` ${tr("· remboursé", "· refunded")} ${fcfa(m.refunded_fcfa)}` : ""}{m.end_reason === "manquee" ? tr(" · le transporteur n'est pas venu", " · the carrier did not come") : ""}</p>
            {m.late && <p className="font-semibold text-red-700">{tr("Le transporteur a dépassé la date d'enlèvement : appelez-le, ou annulez sans frais. Sans enlèvement, vous serez remboursé 3 jours après la date.", "The carrier is past the pick-up date: call them, or cancel for free. Without pick-up, you are refunded 3 days after the date.")}</p>}
            {m.carrier && <p>{tr("Transporteur :", "Carrier:")} <b>{m.carrier}</b> · {m.truck}{m.driver ? <> {tr("· chauffeur", "· driver")} {m.driver}{m.driver_phone ? <> (<a href={`tel:${m.driver_phone}`} className="underline">{m.driver_phone}</a>)</> : ""}</> : ""}</p>}
            {m.status === "en_cours" && <RideLive kind="fret" ride={m.id} stage="route" goal={VILLES[m.destination] ?? null} />}
            {m.status === "disponible" && m.offers_mode && m.offers === 0 && <p>{tr("Aucune offre pour l'instant.", "No offer yet.")}</p>}
            {(offers.get(m.id) ?? []).map((o) => (
              <form key={o.id} action={chooseOffer} className="flex flex-wrap items-center justify-between gap-2 rounded bg-sand p-3">
                <input type="hidden" name="offer" value={o.id} />
                <div><p><b className="text-base">{fcfa(o.price_fcfa)}</b> · {o.carrier}{o.fleet ? tr(" (entreprise)", " (company)") : ""} · {starsText(o.stars, o.ratings)}</p>
                  <p>{o.truck} · {o.delivered} {tr("livraison(s) sur Transvia", "delivery(ies) on Transvia")}{o.dropped > 0 ? ` · ${o.dropped} ${tr("désistement(s) en 6 mois", "withdrawal(s) in 6 months")}` : ""}</p>{o.note && <p className="text-navy/70">« {o.note} »</p>}</div>
                <PinField />
                <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Choisir et payer", "Choose and pay")}</button>
              </form>
            ))}
            {m.otp && <p className="rounded bg-amber/20 p-2">{tr("Code de livraison à donner à", "Delivery code to give to")} {m.recipient_name} : <b className="text-lg tracking-widest">{m.otp}</b><br />{tr("Il se donne seulement quand la marchandise est reçue.", "It is given only once the goods are received.")}</p>}
            {photos.has(m.id) && <ColisPhotos service="fret" parcelId={m.id} photos={photos.get(m.id)!} />}
            {m.held && <p className="font-semibold">{tr("L'argent reste gardé jusqu'à la décision sur votre litige.", "The money stays held until your dispute is decided.")}</p>}
            {m.status === "livree" && (m.rated ? <p>{tr("Votre note :", "Your rating:")} {m.rated} ★</p> : <RateForm mission={m.id} from="/fret" who={tr("le transporteur", "the carrier")} />)}
            {m.claim_open ? <p className="font-semibold">{tr("Votre litige est en cours d'examen.", "Your dispute is being reviewed.")}</p> : m.can_claim && <ClaimForm mission={m.id} from="/fret" />}
            {m.refund_now !== null && (
              <form action={cancelMission} className="flex flex-wrap items-center gap-2"><input type="hidden" name="mission" value={m.id} />
                <button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">{tr("Annuler", "Cancel")}</button>
                <span className="text-xs text-navy/70">{!m.paid ? tr("Gratuit", "Free") : m.refund_now === m.price_fcfa ? tr("Remboursement total", "Full refund") : `${tr("Remboursement de", "Refund of")} ${fcfa(m.refund_now)} ${tr("(10 % de frais)", "(10% fee)")}`}</span></form>
            )}
          </div>
        ))}
      </section>
      {claims.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Mes litiges", "My disputes")}</h2>
          {claims.map((c) => <p key={c.id} className="border-t pt-2"><b>{c.ref}</b> · {c.trip} ({c.mission_ref}) · {tx(FRET_CLAIM_LABELS[c.kind])} · <b>{tx(FRET_CLAIM_STATUS[c.status])}</b>{c.refund_fcfa > 0 ? ` · ${fcfa(c.refund_fcfa)} ${tr("remboursés au client", "refunded to the client")}` : ""}{c.decision_note ? <><br />{c.decision_note}</> : ""}</p>)}
        </section>
      )}
    </div>
  );
}
