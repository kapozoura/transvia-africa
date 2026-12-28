import { getTr } from "@/lib/langue";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import RentalPhotos, { type RentalPhoto } from "@/components/RentalPhotos";
import { nombre, RENTAL_KIND_LABELS, RENTAL_STATUS_LABELS } from "@/lib/roles";
import { cancelRental, declareReturn, openDispute, rateRental } from "../actions";

export const dynamic = "force-dynamic";

type Vehicle = { model: string; kind: string; plate: string; city: string; area: string };
const OPEN = ["demandee", "acceptee", "en_cours", "litige"];

export default async function MesLocationsPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDay, fcfa } = getTr();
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
  const { data: photoRows } = await supabase.rpc("rental_photo_list", { p_refs: [...list.map((b) => b.id)] });
  const year = new Date().getUTCFullYear();
  const sum = (((await supabase.rpc("rental_my_year", { p_year: year })).data ?? []) as { trips: number; days: number; spent_fcfa: number; kept_fcfa: number }[])[0];
  const photosOf = (ref: string, place?: string) => ((photoRows ?? []) as RentalPhoto[]).filter((p) => p.ref === ref && (!place || p.place === place));
  return (
    <div className="space-y-5">
      {list.some((b) => ["demandee", "acceptee"].includes(b.status)) && <AutoRefresh seconds={20} />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Mes locations", "My rentals")}</h1>
        <Link href="/location" className="text-sm font-semibold underline">{tr("Louer un véhicule", "Rent a vehicle")}</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {held > 0 && <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{tr("Caution actuellement bloquée :", "Deposit currently held:")} <b>{fcfa(held)}</b></p>}
      {sum && sum.spent_fcfa > 0 && <p className="rounded-xl bg-white p-4 text-sm shadow-sm">{tr("En", "In")} {year} : {sum.trips} {tr("location(s) terminée(s),", "rental(s) completed,")} {sum.days} {tr("jour(s)", "day(s)")} · {tr("payé", "paid")} <b>{fcfa(sum.spent_fcfa)}</b>{sum.kept_fcfa > 0 ? ` · ${tr("retenu sur caution", "kept from the deposit")} ${fcfa(sum.kept_fcfa)}` : ""}</p>}
      {list.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune location pour le moment.", "No rental yet.")}</p>}
      {list.map((b) => {
        const v = (Array.isArray(b.rental_vehicles) ? b.rental_vehicles[0] : b.rental_vehicles) as Vehicle | null;
        const x = extra.get(b.id);
        return (
          <section key={b.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <p className="font-bold">{v?.model} <span className="text-sm font-normal">· {v ? tx(RENTAL_KIND_LABELS[v.kind]) : ""} {v?.plate} · {v?.area}, {v?.city}</span></p>
            <p className="text-sm text-navy/70">{tr("Du", "from")} {fmtDay(b.start_date)} {tr("au", "to")} {fmtDay(b.end_date)} · {b.with_driver ? tr("avec chauffeur", "with driver") : tr("sans chauffeur", "without driver")} · {fcfa(b.rental_fcfa)}{b.deposit_fcfa > 0 ? ` ${tr("+ caution", "+ deposit")} ${fcfa(b.deposit_fcfa)}` : ""} · {b.ref}</p>
            <p className="text-sm font-bold">{tx(RENTAL_STATUS_LABELS[b.status])}</p>
            {x?.name && <p className="text-sm">{tr("Loueur :", "Owner:")} <b>{x.name}</b>{x.phone ? <> · <a href={`tel:${x.phone}`} className="underline">{x.phone}</a></> : null}</p>}
            {x?.code && <p className="rounded bg-amber/20 p-2 text-sm">{tr("Code de remise :", "Handover code:")} <b className="text-lg tracking-widest">{x.code}</b><br />{tr("Donnez-le au loueur seulement après avoir vu le véhicule et relevé le compteur ensemble.", "Give it to the owner only after you have seen the vehicle and read the odometer together.")}</p>}
            {b.start_km !== null && <p className="text-sm">{tr("Départ :", "Start:")} {nombre(b.start_km)} km{b.start_note ? ` · ${b.start_note}` : ""}{b.end_km !== null ? ` ${tr("· Retour :", "· Return:")} ${nombre(b.end_km)} km` : ""}</p>}
            {["acceptee", "en_cours", "litige", "terminee"].includes(b.status) && (
              <div className="space-y-2 rounded border p-3">
                <RentalPhotos title={tr("État des lieux au départ", "Condition at pick-up")} photos={photosOf(b.id, "depart")} alt={tr("État au départ", "Condition at pick-up")} add={["acceptee", "en_cours"].includes(b.status) ? b.id : undefined} step="depart" />
                {b.status !== "acceptee" && <RentalPhotos title={tr("État des lieux au retour", "Condition at return")} photos={photosOf(b.id, "retour")} alt={tr("État au retour", "Condition at return")} add={["en_cours", "litige"].includes(b.status) ? b.id : undefined} step="retour" />}
                {b.status !== "terminee" && <p className="text-xs text-navy/70">{tr("Photographiez les quatre côtés, l'intérieur et le compteur. Les photos servent de preuve en cas de problème : elles ne s'effacent pas.", "Photograph the four sides, the inside and the odometer. Photos are used as proof if there is a problem: they cannot be deleted.")}</p>}
              </div>
            )}
            {b.dispute_note && <p className="text-sm">{tr("Problème signalé :", "Problem reported:")} {b.dispute_note}</p>}
            {b.decision_note && <p className="text-sm">{tr("Décision Transvia :", "Transvia's decision:")} {b.decision_note}</p>}
            {b.rental_refund_fcfa > 0 && <p className="text-sm">{tr("Location remboursée :", "Rental refunded:")} {fcfa(b.rental_refund_fcfa)}</p>}
            {b.deposit_kept_fcfa > 0 && <p className="text-sm text-red-700">{tr("Retenu sur la caution :", "Kept from the deposit:")} {fcfa(b.deposit_kept_fcfa)}</p>}
            {["demandee", "acceptee"].includes(b.status) && (
              <form action={cancelRental}><input type="hidden" name="booking" value={b.id} />
                <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">{tr("Annuler", "Cancel")}</button>
                <span className="ms-2 text-xs text-navy/70">{b.status === "demandee" ? tr("Remboursement intégral", "Full refund") : tr("Gratuit jusqu'à 24 h avant le premier jour, puis 50 % de la location", "Free up to 24 h before the first day, then 50% of the rental")}</span></form>
            )}
            {b.status === "en_cours" && (
              <div className="space-y-2">
                {b.return_declared_at ? <p className="text-sm font-semibold">{tr("Retour déclaré : le loueur a 48 h pour confirmer.", "Return declared: the owner has 48 h to confirm.")}</p> : (
                  <form action={declareReturn}><input type="hidden" name="booking" value={b.id} /><button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("J'ai rendu le véhicule", "I have returned the vehicle")}</button></form>
                )}
                <form action={openDispute} className="flex flex-wrap gap-2"><input type="hidden" name="booking" value={b.id} />
                  <input name="note" required minLength={5} placeholder={tr("Panne, désaccord…", "Breakdown, disagreement…")} aria-label={tr("Décrivez le problème", "Describe the problem")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" />
                  <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">{tr("Signaler un problème", "Report a problem")}</button></form>
              </div>
            )}
            {b.status === "terminee" && !b.owner_stars && (
              <form action={rateRental} className="flex items-center gap-2 text-sm"><input type="hidden" name="booking" value={b.id} />
                <select name="stars" defaultValue="5" aria-label={tr("Note", "Rating")} className="rounded border px-2 py-1">{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n}/5</option>)}</select>
                <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Noter cette location", "Rate this rental")}</button></form>
            )}
          </section>
        );
      })}
    </div>
  );
}
