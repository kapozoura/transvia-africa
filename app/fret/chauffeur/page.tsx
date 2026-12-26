import Link from "next/link";
import VehicleDocuments from "@/components/VehicleDocuments";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import { FRET_CARGO_LABELS, FRET_STATUS_LABELS, FRET_TRUCK_LABELS, fcfa } from "@/lib/roles";
import { acceptMission, addTruck, deliverMission, driverCancel, startMission } from "../actions";

export const dynamic = "force-dynamic";

type Open = { id: string; ref: string; origin: string; destination: string; pickup_address: string; delivery_address: string; pickup_date: string;
  cargo_type: string; truck_type: string; description: string; weight_kg: number; volume_m3: number; km: number; price_fcfa: number };

export default async function FretDriverPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: role }, { data: trucks }, { data: mine }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "chauffeur_fret").eq("status", "actif").limit(1),
    supabase.from("fret_trucks").select("id, plate, model, truck_type, volume_m3, payload_kg, approved").eq("owner_id", user!.id).order("created_at"),
    supabase.from("fret_missions").select("id, ref, status, origin, destination, pickup_address, delivery_address, pickup_date, description, weight_kg, volume_m3, price_fcfa, recipient_name, recipient_phone, truck_id")
      .eq("driver_id", user!.id).in("status", ["acceptee", "en_cours"]).order("pickup_date"),
  ]);
  const hasRole = (role ?? []).length > 0;
  const approved = (trucks ?? []).filter((t) => t.approved);
  const open = hasRole && approved.length > 0 ? (((await supabase.rpc("fret_open_missions")).data ?? []) as Open[]) : [];
  const { data: docRows } = await supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).eq("subject", "vehicule").is("replaced_at", null);
  const docs = (docRows ?? []) as Doc[];
  return (
    <div className="space-y-5">
      {hasRole && <AutoRefresh seconds={20} />}
      <div className="flex items-center justify-between">
        <h1 className="text-2xl font-extrabold">Espace chauffeur — Fret</h1>
        <Link href="/fret" className="text-sm font-semibold underline">Expédier du fret</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {!hasRole ? (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">Le rôle « Chauffeur Fret » n&apos;est pas actif. Demandez-le depuis <Link href="/compte" className="underline">Mon compte</Link> ; l&apos;équipe Transvia le valide après vérification.</p>
      ) : (
        <>
          <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <h2 className="font-bold">Mes camions</h2>
            {(trucks ?? []).map((t) => (
              <div key={t.id} className="space-y-1">
              <p className="text-sm">{t.plate} — {t.model} · {FRET_TRUCK_LABELS[t.truck_type]} · {t.volume_m3} m³ · {t.payload_kg} kg · <b>{t.approved ? "Approuvé" : "En attente d'approbation Transvia"}</b></p>
              <VehicleDocuments vehicleId={t.id} docs={docs} />
              </div>
            ))}
            <form action={addTruck} className="flex flex-wrap gap-2">
              <input name="plate" required placeholder="Plaque" className="rounded border px-2 py-1" />
              <input name="model" required placeholder="Modèle" className="rounded border px-2 py-1" />
              <select name="truck_type" className="rounded border px-2 py-1">{Object.entries(FRET_TRUCK_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
              <input name="volume" required inputMode="decimal" placeholder="Volume m³" className="w-24 rounded border px-2 py-1" />
              <input name="payload" required type="number" min={500} placeholder="Charge utile kg" className="w-36 rounded border px-2 py-1" />
              <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">Ajouter</button>
            </form>
          </section>

          {(mine ?? []).map((m) => (
            <section key={m.id} className="space-y-2 rounded-xl border-2 border-amber bg-white p-4 shadow-sm">
              <p className="text-sm font-bold text-amber-700">{FRET_STATUS_LABELS[m.status]}</p>
              <p className="font-bold">{m.origin} → {m.destination} <span className="text-sm font-normal">· {m.description} · {m.weight_kg} kg · {m.volume_m3} m³ · {fcfa(m.price_fcfa)} ({m.ref})</span></p>
              <p className="text-sm">Enlèvement le {m.pickup_date} : {m.pickup_address}<br />Livraison : {m.delivery_address} — {m.recipient_name} ({m.recipient_phone})</p>
              {m.status === "acceptee" && (
                <div className="space-y-2">
                  <form action={startMission} className="flex gap-2">
                    <input type="hidden" name="mission" value={m.id} />
                    <input name="measured" required type="number" min={1} placeholder="Poids constaté à l'enlèvement (kg)" className="w-72 rounded border px-2 py-2" />
                    <button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">Enlever et partir</button>
                  </form>
                  <form action={driverCancel}><input type="hidden" name="mission" value={m.id} /><button className="rounded border border-red-600 px-3 py-1 text-xs font-bold text-red-700" type="submit">Me désister</button></form>
                </div>
              )}
              {m.status === "en_cours" && (
                <form action={deliverMission} className="flex gap-2">
                  <input type="hidden" name="mission" value={m.id} />
                  <input name="otp" required inputMode="numeric" maxLength={6} placeholder="Code donné par le destinataire" className="w-64 rounded border px-2 py-2" />
                  <button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">Confirmer la livraison</button>
                </form>
              )}
            </section>
          ))}

          <section className="space-y-2">
            <h2 className="font-bold">Missions disponibles ({open.length})</h2>
            {approved.length === 0 && <p className="text-sm text-navy/60">Il faut d&apos;abord un camion approuvé par Transvia.</p>}
            {open.map((o) => (
              <form key={o.id} action={acceptMission} className="space-y-1 rounded-xl bg-white p-4 shadow-sm">
                <input type="hidden" name="mission" value={o.id} />
                <p className="font-bold">{o.origin} → {o.destination} · {o.km} km · <span className="text-green-700">vous gagnez {fcfa(Math.round(o.price_fcfa * 0.92))}</span></p>
                <p className="text-sm text-navy/70">{o.description} ({FRET_CARGO_LABELS[o.cargo_type]}) · {o.weight_kg} kg · {o.volume_m3} m³ · {FRET_TRUCK_LABELS[o.truck_type]} · enlèvement le {o.pickup_date}</p>
                <div className="flex gap-2">
                  <select name="truck" className="rounded border px-2 py-1">{approved.filter((t) => t.truck_type === o.truck_type).map((t) => <option key={t.id} value={t.id}>{t.plate}</option>)}</select>
                  <button className="rounded bg-amber px-4 py-1 font-bold text-navy" type="submit">Accepter</button>
                </div>
              </form>
            ))}
          </section>
        </>
      )}
    </div>
  );
}
