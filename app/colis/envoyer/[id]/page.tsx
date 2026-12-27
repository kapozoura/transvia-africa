import Link from "next/link";
import PayBy from "@/components/PayBy";
import { notFound } from "next/navigation";
import PlaceFields from "@/components/PlaceFields";
import type { Relay } from "@/lib/colis";
import { createClient } from "@/lib/supabase/server";
import { COLIS_SERVICE_LABELS, COLIS_SIZE_LABELS, COLIS_TIER_LABELS, dayPlus, fcfa, fmtDate } from "@/lib/roles";
import { createParcel } from "../../actions";

export const dynamic = "force-dynamic";

type SP = { weight?: string; size?: string; service?: string; tier?: string; error?: string };
const day = (iso: string, plus = 0) => new Date(Date.parse(iso) + plus * 86400000).toISOString().slice(0, 10);

export default async function SendPage({ params, searchParams }: { params: { id: string }; searchParams: SP }) {
  const supabase = createClient();
  const { data: dep } = await supabase.from("bus_departures").select("id, origin, destination, departs_at, arrives_at").eq("id", params.id).maybeSingle();
  if (!dep) notFound();
  const weight = searchParams.weight ?? "2";
  const size = searchParams.size ?? "petit";
  const service = searchParams.service ?? "standard";
  const tier = searchParams.tier ?? "standard";
  const [{ data: q, error: qErr }, { data: feeRows }, { data: from }, { data: to }] = await Promise.all([
    supabase.rpc("colis_quote", { p_departure: params.id, p_weight: Number(weight.replace(",", ".")), p_size: size, p_service: service, p_tier: tier }),
    supabase.rpc("colis_fees", { p_size: size }),
    supabase.rpc("colis_relay_list", { p_city: dep.origin }),
    supabase.rpc("colis_relay_list", { p_city: dep.destination }),
  ]);
  const quote = (Array.isArray(q) ? q[0] : q) as { transport: number; insurance: number; total: number } | null;
  const fees = ((feeRows ?? []) as { domicile: number; relais: number }[])[0] ?? { domicile: 0, relais: 0 };

  return (
    <div className="space-y-4">
      <Link href="/colis" className="text-sm font-semibold underline">← Retour</Link>
      <h1 className="text-2xl font-extrabold">Colis {dep.origin} → {dep.destination}</h1>
      <p className="text-sm text-navy/70">Départ de l&apos;autocar : {fmtDate(dep.departs_at)}, arrivée prévue {fmtDate(dep.arrives_at)}.</p>
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}

      <form className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">1. Votre colis</h2>
        <div className="flex flex-wrap gap-2">
          <label className="text-sm"><input name="weight" defaultValue={weight} inputMode="decimal" className="w-20 rounded border px-2 py-2" aria-label="Poids en kg" /> kg</label>
          <select name="size" aria-label="Taille" defaultValue={size} className="rounded border px-2 py-2">{Object.entries(COLIS_SIZE_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          <select name="service" aria-label="Service" defaultValue={service} className="rounded border px-2 py-2">{Object.entries(COLIS_SERVICE_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          <select name="tier" aria-label="Formule" defaultValue={tier} className="max-w-full rounded border px-2 py-2">{Object.entries(COLIS_TIER_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Calculer le prix</button>
        </div>
        {quote ? (
          <p className="text-sm">Transport {fcfa(quote.transport)} + assurance {fcfa(quote.insurance)} = <b>{fcfa(quote.total)}</b></p>
        ) : (
          <p className="text-sm font-semibold text-red-700">{qErr?.code === "P0001" ? qErr.message : "Prix indisponible : vérifiez le poids et la taille."}</p>
        )}
      </form>

      {quote && (
        <form action={createParcel} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">2. Collecte, livraison et destinataire</h2>
          <input type="hidden" name="departure" value={dep.id} /><input type="hidden" name="weight" value={weight} /><input type="hidden" name="size" value={size} /><input type="hidden" name="service" value={service} /><input type="hidden" name="tier" value={tier} />
          <PlaceFields prefix="pick" title="Collecte" station="Je dépose en gare" city={dep.origin} relays={(from ?? []) as Relay[]} fees={fees} min={dayPlus(0)} max={day(dep.departs_at)} contact="Vous, sauf indication" />
          <PlaceFields prefix="deliv" title="Livraison" station="Retrait en gare" city={dep.destination} relays={(to ?? []) as Relay[]} fees={fees} min={day(dep.arrives_at)} max={day(dep.arrives_at, 7)} contact="Le destinataire" />
          <input name="recipient_name" required minLength={2} aria-label="Nom du destinataire" placeholder="Nom du destinataire" className="w-full rounded border px-3 py-2" />
          <input name="recipient_phone" required type="tel" aria-label="Téléphone du destinataire" placeholder="Téléphone du destinataire (10 chiffres)" className="w-full rounded border px-3 py-2" />
          <input name="declared" type="number" required min={1000} step={500} aria-label="Valeur du contenu" placeholder="Valeur du contenu (FCFA)" className="w-full rounded border px-3 py-2" />
          <label className="flex items-start gap-2 text-sm"><input type="checkbox" name="ack" required className="mt-1" />
            Je certifie que le colis ne contient ni explosif, ni produit inflammable, illicite ou dangereux.</label>
<PayBy service="colis" />
          <button className="w-full rounded bg-amber px-5 py-3 font-bold text-navy" type="submit">Payer</button>
          <p className="text-xs text-navy/60">Vous payez {fcfa(quote.total)}, plus la collecte et la livraison si vous les choisissez. La collecte finit au moins 2 h avant le départ. Si aucun coursier n&apos;est disponible, vous pouvez passer en gare et ce prix vous est rendu.</p>
        </form>
      )}
    </div>
  );
}
