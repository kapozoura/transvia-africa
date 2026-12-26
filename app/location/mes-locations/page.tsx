import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import { RENTAL_KIND_LABELS, RENTAL_STATUS_LABELS, fcfa, fmtDay } from "@/lib/roles";
import { cancelRental, declareReturn, openDispute, rateRental } from "../actions";

export const dynamic = "force-dynamic";

type Vehicle = { model: string; kind: string; plate: string; city: string; area: string };
const OPEN = ["demandee", "acceptee", "en_cours", "litige"];

export default async function MesLocationsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("rental_sweep");
  const { data } = await supabase.from("rental_bookings")
    .select("id, ref, status, start_date, end_date, with_driver, rental_fcfa, deposit_fcfa, start_km, end_km, start_note, return_declared_at, dispute_note, decision_note, rental_refund_fcfa, deposit_kept_fcfa, owner_stars, rental_vehicles(model, kind, plate, city, area)")
    .eq("renter_id", user!.id).order("created_at", { ascending: false }).limit(30);
  const list = data ?? [];
  const extra = new Map<string, { code: string | null; name?: string; phone?: string | null }>();
  await Promise.all(list.filter((b) => ["acceptee", "en_cours", "litige"].includes(b.status)).map(async (b) => {
    const [{ data: code }, { data: c }] = await Promise.all([supabase.rpc("rental_my_code", { p_booking: b.id }), supabase.rpc("rental_contact", { p_booking: b.id })]);
    extra.set(b.id, { code: code as string | null, name: c?.[0]?.full_name, phone: c?.[0]?.phone });
  }));
  const held = list.filter((b) => OPEN.includes(b.status)).reduce((s, b) => s + b.deposit_fcfa, 0);
  return (
    <div className="space-y-5">
      {list.some((b) => ["demandee", "acceptee"].includes(b.status)) && <AutoRefresh seconds={20} />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">Mes locations</h1>
        <Link href="/location" className="text-sm font-semibold underline">Louer un véhicule</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {held > 0 && <p className="rounded-xl bg-white p-4 text-sm shadow-sm">Caution actuellement bloquée : <b>{fcfa(held)}</b></p>}
      {list.length === 0 && <p className="text-sm text-navy/60">Aucune location pour le moment.</p>}
      {list.map((b) => {
        const v = (Array.isArray(b.rental_vehicles) ? b.rental_vehicles[0] : b.rental_vehicles) as Vehicle | null;
        const x = extra.get(b.id);
        return (
          <section key={b.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <p className="font-bold">{v?.model} <span className="text-sm font-normal">· {v ? RENTAL_KIND_LABELS[v.kind] : ""} {v?.plate} · {v?.area}, {v?.city}</span></p>
            <p className="text-sm text-navy/70">Du {fmtDay(b.start_date)} au {fmtDay(b.end_date)} · {b.with_driver ? "avec chauffeur" : "sans chauffeur"} · {fcfa(b.rental_fcfa)}{b.deposit_fcfa > 0 ? ` + caution ${fcfa(b.deposit_fcfa)}` : ""} · {b.ref}</p>
            <p className="text-sm font-bold">{RENTAL_STATUS_LABELS[b.status]}</p>
            {x?.name && <p className="text-sm">Loueur : <b>{x.name}</b>{x.phone ? <> · <a href={`tel:${x.phone}`} className="underline">{x.phone}</a></> : null}</p>}
            {x?.code && <p className="rounded bg-amber/20 p-2 text-sm">Code de remise : <b className="text-lg tracking-widest">{x.code}</b><br />Donnez-le au loueur seulement après avoir vu le véhicule et relevé le compteur ensemble.</p>}
            {b.start_km !== null && <p className="text-sm">Départ : {b.start_km} km{b.start_note ? ` · ${b.start_note}` : ""}{b.end_km !== null ? ` · Retour : ${b.end_km} km` : ""}</p>}
            {b.dispute_note && <p className="text-sm">Problème signalé : {b.dispute_note}</p>}
            {b.decision_note && <p className="text-sm">Décision Transvia : {b.decision_note}</p>}
            {b.rental_refund_fcfa > 0 && <p className="text-sm">Location remboursée : {fcfa(b.rental_refund_fcfa)}</p>}
            {b.deposit_kept_fcfa > 0 && <p className="text-sm text-red-700">Retenu sur la caution : {fcfa(b.deposit_kept_fcfa)}</p>}
            {["demandee", "acceptee"].includes(b.status) && (
              <form action={cancelRental}><input type="hidden" name="booking" value={b.id} />
                <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">Annuler</button>
                <span className="ml-2 text-xs text-navy/60">{b.status === "demandee" ? "Remboursement intégral" : "Gratuit jusqu'à 24 h avant le premier jour, puis 50 % de la location"}</span></form>
            )}
            {b.status === "en_cours" && (
              <div className="space-y-2">
                {b.return_declared_at ? <p className="text-sm font-semibold">Retour déclaré : le loueur a 48 h pour confirmer.</p> : (
                  <form action={declareReturn}><input type="hidden" name="booking" value={b.id} /><button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">J&apos;ai rendu le véhicule</button></form>
                )}
                <form action={openDispute} className="flex flex-wrap gap-2"><input type="hidden" name="booking" value={b.id} />
                  <input name="note" required minLength={5} placeholder="Panne, désaccord…" aria-label="Décrivez le problème" className="min-w-0 flex-1 rounded border px-2 py-1" />
                  <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">Signaler un problème</button></form>
              </div>
            )}
            {b.status === "terminee" && !b.owner_stars && (
              <form action={rateRental} className="flex items-center gap-2 text-sm"><input type="hidden" name="booking" value={b.id} />
                <select name="stars" defaultValue="5" aria-label="Note" className="rounded border px-2 py-1">{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n}/5</option>)}</select>
                <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">Noter cette location</button></form>
            )}
          </section>
        );
      })}
    </div>
  );
}
