import { getTr } from "@/lib/langue";
import Link from "next/link";
import FavPick from "@/components/FavPick";
import PayBy from "@/components/PayBy";
import { notFound } from "next/navigation";
import PlaceFields from "@/components/PlaceFields";
import type { Relay } from "@/lib/colis";
import { getFavorites } from "@/lib/favoris";
import { createClient } from "@/lib/supabase/server";
import { COLIS_SERVICE_LABELS, COLIS_SIZE_LABELS, COLIS_TIER_LABELS, dayPlus, fcfa } from "@/lib/roles";
import { createParcel } from "../../actions";

export const dynamic = "force-dynamic";

type SP = { weight?: string | string[]; size?: string | string[]; add?: string; del?: string; service?: string; tier?: string; error?: string };
const day = (iso: string, plus = 0) => new Date(Date.parse(iso) + plus * 86400000).toISOString().slice(0, 10);

export default async function SendPage({ params, searchParams }: { params: { id: string }; searchParams: SP }) {
  const { en, tr, tx, fmtDate } = getTr();
  const supabase = createClient();
  const { data: dep } = await supabase.from("bus_departures").select("id, origin, destination, departs_at, arrives_at").eq("id", params.id).maybeSingle();
  if (!dep) notFound();
  // Un envoi compte de 1 à 5 colis : un poids et une taille chacun.
  const sizes = [searchParams.size ?? []].flat();
  let items = [searchParams.weight ?? "2"].flat().slice(0, 5).map((w, i) => ({ weight: w, size: sizes[i] ?? "petit" }));
  if (searchParams.del && items.length > 1) items = items.filter((_, i) => i !== Number(searchParams.del));
  if (searchParams.add && items.length < 5) items.push({ weight: "2", size: "petit" });
  const service = searchParams.service ?? "standard";
  const tier = searchParams.tier ?? "standard";
  const [{ data: q, error: qErr }, feeRows, { data: from }, { data: to }] = await Promise.all([
    supabase.rpc("colis_quote_many", { p_departure: params.id, p_items: items.map((x) => ({ weight: x.weight.replace(",", "."), size: x.size })), p_service: service, p_tier: tier }),
    Promise.all(items.map((x) => supabase.rpc("colis_fees", { p_size: x.size }).then((r) => ((r.data ?? []) as { domicile: number; relais: number }[])[0] ?? { domicile: 0, relais: 0 }))),
    supabase.rpc("colis_relay_list", { p_city: dep.origin }),
    supabase.rpc("colis_relay_list", { p_city: dep.destination }),
  ]);
  const quote = (Array.isArray(q) ? q[0] : q) as { transport: number; insurance: number; total: number } | null;
  const fees = feeRows.reduce((a, b) => ({ domicile: a.domicile + b.domicile, relais: a.relais + b.relais }));
  const favs = await getFavorites();
  const people = favs.filter((f) => f.kind === "personne");
  const places = favs.filter((f) => f.kind === "adresse");
  const many = items.length > 1;

  return (
    <div className="space-y-4">
      <Link href="/colis" className="text-sm font-semibold underline">{tr("← Retour", "← Back")}</Link>
      <h1 className="text-2xl font-extrabold">{tr("Colis", "Parcel")} {dep.origin} → {dep.destination}</h1>
      <p className="text-sm text-navy/70">{tr("Départ de l'autocar :", "Coach departure:")} {fmtDate(dep.departs_at)}{tr(", arrivée prévue", ", expected arrival")} {fmtDate(dep.arrives_at)}.</p>
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}

      <form className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{many ? tr("1. Vos colis", "1. Your parcels") : tr("1. Votre colis", "1. Your parcel")}</h2>
        {items.map((x, i) => (
          <div key={`${i}-${items.length}`} className="flex flex-wrap items-center gap-2">
            {many && <b className="w-14 text-sm">{tr("Colis", "Parcel")} {i + 1}</b>}
            <label className="text-sm"><input name="weight" defaultValue={x.weight} inputMode="decimal" className="w-16 rounded border px-2 py-2" aria-label={tr("Poids en kg", "Weight in kg")} /> kg</label>
            <select name="size" aria-label={tr("Taille", "Size")} defaultValue={x.size} className="rounded border px-2 py-2">{Object.entries(COLIS_SIZE_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
            {many && <button name="del" value={i} aria-label={`${tr("Retirer le colis", "Remove parcel")} ${i + 1}`} className="text-sm font-semibold underline" type="submit">{tr("Retirer", "Remove")}</button>}
          </div>
        ))}
        <div className="flex flex-wrap gap-2">
          <select name="service" aria-label="Service" defaultValue={service} className="rounded border px-2 py-2">{Object.entries(COLIS_SERVICE_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
          <select name="tier" aria-label={tr("Formule", "Cover")} defaultValue={tier} className="max-w-full rounded border px-2 py-2">{Object.entries(COLIS_TIER_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Calculer le prix", "Calculate the price")}</button>
          {items.length < 5 && <button name="add" value="1" className="rounded border border-navy px-4 py-2 font-bold" type="submit">{tr("Ajouter un colis", "Add a parcel")}</button>}
        </div>
        {quote ? (
          <p className="text-sm">Transport {fcfa(quote.transport)} {tr("+ assurance", "+ insurance")} {fcfa(quote.insurance)} = <b>{fcfa(quote.total)}</b></p>
        ) : (
          <p className="text-sm font-semibold text-red-700">{qErr?.code === "P0001" ? tx(qErr.message) : tr("Prix indisponible : vérifiez le poids et la taille.", "Price unavailable: check the weight and size.")}</p>
        )}
      </form>

      {quote && (
        <form action={createParcel} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">{tr("2. Collecte, livraison et destinataire", "2. Collection, delivery and recipient")}</h2>
          <input type="hidden" name="departure" value={dep.id} />{items.map((x, i) => <span key={i} hidden><input type="hidden" name="weight" value={x.weight} /><input type="hidden" name="size" value={x.size} /></span>)}<input type="hidden" name="service" value={service} /><input type="hidden" name="tier" value={tier} />
          <PlaceFields en={en} places={places} prefix="pick" title={tr("Collecte", "Collection")} station={tr("Je dépose en gare", "I drop it at the station")} city={dep.origin} relays={(from ?? []) as Relay[]} fees={fees} min={dayPlus(0)} max={day(dep.departs_at)} contact={tr("Vous, sauf indication", "You, unless stated")} />
          <PlaceFields en={en} places={places} prefix="deliv" title={tr("Livraison", "Delivery")} station={tr("Retrait en gare", "Collected at the station")} city={dep.destination} relays={(to ?? []) as Relay[]} fees={fees} min={day(dep.arrives_at)} max={day(dep.arrives_at, 7)} contact={tr("Le destinataire", "The recipient")} />
          <FavPick label={tr("Destinataire favori", "Favourite recipient")} items={people.map((p) => ({ id: p.id, label: p.name, values: { recipient_name: p.name, recipient_phone: p.phone ?? "" } }))} />
          <input name="recipient_name" required minLength={2} aria-label={tr("Nom du destinataire", "Recipient's name")} placeholder={tr("Nom du destinataire", "Recipient's name")} className="w-full rounded border px-3 py-2" />
          <input name="recipient_phone" required type="tel" aria-label={tr("Téléphone du destinataire", "Recipient's phone")} placeholder={tr("Téléphone du destinataire (10 chiffres)", "Recipient's phone (10 digits)")} className="w-full rounded border px-3 py-2" />
          {items.map((_, i) => <input key={i} name="declared" type="number" required min={1000} step={500} aria-label={many ? `${tr("Valeur du colis", "Value of parcel")} ${i + 1}` : tr("Valeur du contenu", "Value of the contents")} placeholder={many ? `${tr("Valeur du colis", "Value of parcel")} ${i + 1} (FCFA)` : tr("Valeur du contenu (FCFA)", "Value of the contents (FCFA)")} className="w-full rounded border px-3 py-2" />)}
          <label className="flex items-start gap-2 text-sm"><input type="checkbox" name="keep_fav" className="mt-1" />{tr("Garder ce destinataire dans mes favoris", "Keep this recipient in my favourites")}</label>
          <label className="flex items-start gap-2 text-sm"><input type="checkbox" name="ack" required className="mt-1" />
            {many ? tr("Je certifie que ces colis ne contiennent", "I certify that these parcels contain") : tr("Je certifie que le colis ne contient", "I certify that the parcel contains")} {tr("ni explosif, ni produit inflammable, illicite ou dangereux.", "nothing explosive, flammable, illegal or dangerous.")}</label>
<PayBy service="colis" />
          <button className="w-full rounded bg-amber px-5 py-3 font-bold text-navy" type="submit">{tr("Payer", "Pay")}</button>
          <p className="text-xs text-navy/60">{tr("Vous payez", "You pay")} {fcfa(quote.total)}{tr(", plus la collecte et la livraison si vous les choisissez. La collecte finit au moins 2 h avant le départ. Si aucun coursier n'est disponible, vous pouvez passer en gare et ce prix vous est rendu.", ", plus collection and delivery if you choose them. Collection ends at least 2 h before departure. If no courier is available, you can go to the station and that price is returned to you.")}</p>
        </form>
      )}
    </div>
  );
}
