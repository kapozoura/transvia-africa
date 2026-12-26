import Link from "next/link";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import { CITIES, FRET_CARGO_LABELS, FRET_STATUS_LABELS, FRET_TRUCK_LABELS, fcfa } from "@/lib/roles";
import { cancelMission, createMission } from "./actions";

export const dynamic = "force-dynamic";

type SP = { from?: string; to?: string; weight?: string; truck?: string; ok?: string; error?: string };

export default async function FretPage({ searchParams }: { searchParams: SP }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("fret_sweep");
  const from = searchParams.from ?? "Abidjan";
  const to = searchParams.to ?? "Bouaké";
  const weight = Number(searchParams.weight ?? 5000);
  const truck = searchParams.truck ?? "semi";
  const { data: q, error: qErr } = await supabase.rpc("fret_quote", { p_origin: from, p_destination: to, p_weight: weight, p_type: truck });
  const quote = (Array.isArray(q) ? q[0] : q) as { km: number; price_fcfa: number } | null;
  const { data: missions } = await supabase.from("fret_missions")
    .select("id, ref, status, origin, destination, pickup_date, truck_type, description, weight_kg, price_fcfa, refunded_fcfa, recipient_name")
    .eq("shipper_id", user!.id)
    .order("created_at", { ascending: false }).limit(20);
  const list = missions ?? [];
  const otps = new Map<string, string>();
  for (const m of list) {
    if (["disponible", "acceptee", "en_cours"].includes(m.status)) {
      const { data } = await supabase.rpc("fret_my_otp", { p_mission: m.id });
      if (data) otps.set(m.id, data as string);
    }
  }
  return (
    <div className="space-y-5">
      {list.some((m) => ["disponible", "acceptee", "en_cours"].includes(m.status)) && <AutoRefresh seconds={15} />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">Fret — marchandises (500 kg et plus)</h1>
        <div className="flex gap-3 text-sm font-semibold">
          <Link href="/suivi" className="underline">Suivre une livraison</Link>
          <Link href="/fret/chauffeur" className="underline">Espace chauffeur Fret</Link>
        </div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}

      <form className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">1. Trajet et type de camion</h2>
        <div className="flex flex-wrap gap-2">
          <select name="from" defaultValue={from} className="rounded border px-2 py-2">{CITIES.map((c) => <option key={c}>{c}</option>)}</select>
          <select name="to" defaultValue={to} className="rounded border px-2 py-2">{CITIES.map((c) => <option key={c}>{c}</option>)}</select>
          <input name="weight" type="number" min={500} step={100} defaultValue={weight} className="w-28 rounded border px-2 py-2" aria-label="Poids en kg" /> <span className="self-center text-sm">kg</span>
          <select name="truck" defaultValue={truck} className="rounded border px-2 py-2">{Object.entries(FRET_TRUCK_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Calculer le prix</button>
        </div>
        {quote ? <p className="text-sm">{quote.km} km · prix du transport : <b>{fcfa(quote.price_fcfa)}</b></p> : <p className="text-sm font-semibold text-red-700">{qErr ? frError(qErr) : ""}</p>}
      </form>

      {quote && (
        <form action={createMission} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">2. Détails et paiement</h2>
          <input type="hidden" name="origin" value={from} /><input type="hidden" name="destination" value={to} />
          <input type="hidden" name="weight" value={weight} /><input type="hidden" name="truck_type" value={truck} />
          <div className="grid gap-2 sm:grid-cols-2">
            <input name="pickup_address" required placeholder="Adresse d'enlèvement" className="rounded border px-3 py-2" />
            <input name="delivery_address" required placeholder="Adresse de livraison" className="rounded border px-3 py-2" />
            <input name="pickup_date" type="date" required className="rounded border px-3 py-2" />
            <select name="cargo" className="rounded border px-3 py-2">{Object.entries(FRET_CARGO_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
            <input name="description" required placeholder="Nature de la marchandise" className="rounded border px-3 py-2" />
            <input name="volume" required inputMode="decimal" placeholder="Volume estimé (m³)" className="rounded border px-3 py-2" />
            <input name="recipient_name" required placeholder="Nom du destinataire" className="rounded border px-3 py-2" />
            <input name="recipient_phone" required placeholder="Téléphone du destinataire (10 chiffres)" className="rounded border px-3 py-2" />
          </div>
          <button className="rounded bg-amber px-5 py-2 font-bold text-navy" type="submit">Payer {fcfa(quote.price_fcfa)} avec mon Wallet et publier</button>
          <p className="text-xs text-navy/60">Le montant est gardé en séquestre et versé au chauffeur à la livraison, contre le code que vous donnez à votre destinataire.</p>
        </form>
      )}

      <section className="space-y-3">
        <h2 className="font-bold">Mes expéditions</h2>
        {list.length === 0 && <p className="text-sm text-navy/60">Aucune expédition.</p>}
        {list.map((m) => (
          <div key={m.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <p className="font-bold">{m.origin} → {m.destination} <span className="text-sm font-normal">· {m.description}</span></p>
              <Link href={`/suivi?ref=${m.ref}`} className="rounded bg-navy px-2 py-1 text-xs font-bold text-white">{m.ref}</Link>
            </div>
            <p className="text-sm text-navy/70">Enlèvement le {m.pickup_date} · {FRET_TRUCK_LABELS[m.truck_type]} · {m.weight_kg} kg · {fcfa(m.price_fcfa)} · pour {m.recipient_name}</p>
            <p className="text-xs font-bold">{FRET_STATUS_LABELS[m.status]}{m.refunded_fcfa > 0 ? ` · remboursé ${fcfa(m.refunded_fcfa)}` : ""}</p>
            {otps.get(m.id) && <p className="rounded bg-amber/20 p-2 text-sm">Code de livraison à donner à {m.recipient_name} : <b className="text-lg tracking-widest">{otps.get(m.id)}</b></p>}
            {["disponible", "acceptee"].includes(m.status) && (
              <form action={cancelMission}><input type="hidden" name="mission" value={m.id} />
                <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">Annuler</button>
                <span className="ml-2 text-xs text-navy/60">{m.status === "disponible" ? "Remboursement intégral" : "Frais de 10 % (chauffeur déjà engagé)"}</span></form>
            )}
          </div>
        ))}
      </section>
    </div>
  );
}
