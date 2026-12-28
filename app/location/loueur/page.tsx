import { getTr } from "@/lib/langue";
import Link from "next/link";
import VehicleDocuments from "@/components/VehicleDocuments";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import RentalPhotos, { type RentalPhoto } from "@/components/RentalPhotos";
import { RENTAL_KIND_LABELS, RENTAL_LISTING_LABELS, RENTAL_STATUS_LABELS, dayPlus } from "@/lib/roles";
import { acceptRental, addRentalVehicle, cancelRental, confirmReturn, handoverRental, openDispute, rateRental, retireVehicle, updateRentalVehicle } from "../actions";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";

export default async function LoueurPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtDay, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("rental_sweep");
  const [{ data: role }, { data: vehicles }, { data: bookings }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "loueur").eq("status", "actif").limit(1),
    supabase.from("rental_vehicles").select("id, kind, plate, model, city, area, price_day_fcfa, deposit_fcfa, self_drive, driver_fee_day_fcfa, status, reason, available").eq("owner_id", user!.id).order("created_at"),
    supabase.from("rental_bookings")
      .select("id, ref, vehicle_id, status, start_date, end_date, with_driver, license_number, rental_fcfa, deposit_fcfa, start_km, return_declared_at, dispute_note, decision_note, owner_net_fcfa, deposit_kept_fcfa, renter_stars")
      .eq("owner_id", user!.id).order("start_date", { ascending: false }).limit(100),
  ]);
  const hasRole = (role ?? []).length > 0;
  const every = vehicles ?? [];
  const cars = every.filter((v) => v.status !== "retiree");
  const all = bookings ?? [];
  const open = all.filter((b) => ["demandee", "acceptee", "en_cours", "litige"].includes(b.status)).reverse();
  const past = all.filter((b) => ["terminee", "annulee", "refusee", "expiree"].includes(b.status));
  const contacts = new Map<string, { full_name: string; phone: string | null }>();
  await Promise.all(open.filter((b) => b.status !== "demandee").map(async (b) => {
    const { data } = await supabase.rpc("rental_contact", { p_booking: b.id });
    if (data?.[0]) contacts.set(b.id, data[0]);
  }));
  const car = (id: string) => every.find((c) => c.id === id);
  const { data: rows } = await supabase.rpc("rental_statement", { p_month: dayPlus(0) });
  const statement = (rows ?? []) as { status: string; days: number; net_fcfa: number; deposit_kept_fcfa: number; commission_fcfa: number }[];
  const sum = (k: "net_fcfa" | "deposit_kept_fcfa" | "commission_fcfa") => statement.reduce((n, r) => n + r[k], 0);
  const revenue = past.reduce((s, b) => s + b.owner_net_fcfa + b.deposit_kept_fcfa, 0);
  const field = "rounded border px-3 py-2";
  const { data: docRows } = await supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).eq("subject", "vehicule").is("replaced_at", null);
  const docs = (docRows ?? []) as Doc[];
  const { data: photoRows } = await supabase.rpc("rental_photo_list", { p_refs: [...cars.map((v) => v.id), ...all.map((b) => b.id)] });
  const photosOf = (ref: string, place?: string) => ((photoRows ?? []) as RentalPhoto[]).filter((p) => p.ref === ref && (!place || p.place === place));
  return (
    <div className="space-y-5">
      {hasRole && <AutoRefresh seconds={30} />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Espace loueur", "Owner space")}</h1>
        <span className="flex flex-wrap gap-x-4 text-sm font-semibold underline">{every.length > 0 && <Link href="/location/loueur/tableau">{tr("Tableau de bord et calendrier", "Dashboard and calendar")}</Link>}<Link href="/location">{tr("Louer un véhicule", "Rent a vehicle")}</Link></span>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {!hasRole && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Le rôle « Loueur de véhicules » n'est pas actif. Demandez-le depuis", "The “Vehicle rental owner” role is not active. Request it from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link> {tr("; l'équipe Transvia le valide après vérification.", "; the Transvia team approves it after checking.")}</p>
      )}

      {open.length > 0 && <h2 className="font-bold">{tr("Demandes et locations en cours (", "Current requests and rentals (")}{open.length})</h2>}
      {open.map((b) => {
        const c = contacts.get(b.id);
        return (
          <section key={b.id} className="space-y-2 rounded-xl border-2 border-amber bg-white p-4 shadow-sm">
            <p className="font-bold">{car(b.vehicle_id)?.model} ({car(b.vehicle_id)?.plate}) <span className="text-sm font-normal">{tr("· du", "· from")} {fmtDay(b.start_date)} {tr("au", "to")} {fmtDay(b.end_date)} · {b.ref}</span></p>
            <p className="text-sm">{b.with_driver ? tr("Avec chauffeur", "With driver") : `${tr("Sans chauffeur · permis", "Without driver · licence")} ${b.license_number ?? "—"}`} {tr("· vous gagnez", "· you earn")} <b>{fcfa(b.rental_fcfa - Math.round(b.rental_fcfa * 0.1))}</b>{b.deposit_fcfa > 0 ? ` ${tr("· caution bloquée", "· deposit held")} ${fcfa(b.deposit_fcfa)}` : ""}</p>
            <p className="text-sm font-bold">{b.status === "demandee" ? tr("Nouvelle demande : répondez sous 24 h", "New request: answer within 24 h") : tx(RENTAL_STATUS_LABELS[b.status])}</p>
            {c && <p className="text-sm">{tr("Locataire :", "Renter:")} <b>{c.full_name}</b>{c.phone ? <> · <a href={`tel:${c.phone}`} className="underline">{c.phone}</a></> : null}</p>}
            {["acceptee", "en_cours", "litige", "terminee"].includes(b.status) && (
              <div className="space-y-2 rounded border p-3">
                <RentalPhotos title={tr("État des lieux au départ", "Vehicle condition at the start")} photos={photosOf(b.id, "depart")} alt={tr("État au départ", "Condition at the start")} add={["acceptee", "en_cours"].includes(b.status) ? b.id : undefined} step="depart" />
                {b.status !== "acceptee" && <RentalPhotos title={tr("État des lieux au retour", "Vehicle condition on return")} photos={photosOf(b.id, "retour")} alt={tr("État au retour", "Condition on return")} add={["en_cours", "litige"].includes(b.status) ? b.id : undefined} step="retour" />}
                {b.status !== "terminee" && <p className="text-xs text-navy/70">{tr("Photographiez les quatre côtés, l'intérieur et le compteur. Les photos servent de preuve en cas de problème : elles ne s'effacent pas.", "Photograph all four sides, the inside and the mileage. The photos are proof if there is a problem: they cannot be deleted.")}</p>}
              </div>
            )}
            {b.dispute_note && <p className="text-sm">{tr("Problème signalé :", "Problem reported:")} {b.dispute_note}</p>}
            {b.status === "demandee" && (
              <div className="flex gap-2">
                <form action={acceptRental}><input type="hidden" name="booking" value={b.id} /><button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Accepter", "Accept")}</button></form>
                <form action={cancelRental}><input type="hidden" name="booking" value={b.id} /><input type="hidden" name="from" value="loueur" /><button className="rounded border border-red-600 px-4 py-2 font-bold text-red-700" type="submit">{tr("Refuser", "Decline")}</button></form>
              </div>
            )}
            {b.status === "acceptee" && (
              <>
                <form action={handoverRental} className="grid gap-2 sm:grid-cols-3">
                  <input type="hidden" name="booking" value={b.id} />
                  <input name="code" required inputMode="numeric" maxLength={6} placeholder={tr("Code du locataire", "Renter's code")} aria-label={tr("Code du locataire", "Renter's code")} className={field} />
                  <input name="km" required type="number" min={0} placeholder={tr("Kilométrage au départ", "Mileage at the start")} aria-label={tr("Kilométrage au départ", "Mileage at the start")} className={field} />
                  <input name="note" placeholder={tr("État, carburant…", "Condition, fuel…")} aria-label={tr("État au départ", "Condition at the start")} className={field} />
                  <button className="rounded bg-green-700 px-4 py-2 font-bold text-white sm:col-span-3" type="submit">{tr("Remettre le véhicule", "Hand over the vehicle")}</button>
                </form>
                <form action={cancelRental}><input type="hidden" name="booking" value={b.id} /><input type="hidden" name="from" value="loueur" /><button className="rounded border border-red-600 px-3 py-1 text-xs font-bold text-red-700" type="submit">{tr("Annuler (le locataire est remboursé intégralement)", "Cancel (the renter gets a full refund)")}</button></form>
              </>
            )}
            {b.status === "en_cours" && (
              <>
                {b.return_declared_at && <p className="rounded bg-amber/20 p-2 text-sm font-semibold">{tr("Le locataire déclare avoir rendu le véhicule. Sans réponse de votre part sous 48 h, la caution lui est rendue.", "The renter says the vehicle has been returned. If you do not answer within 48 h, the deposit goes back to them.")}</p>}
                <form action={confirmReturn} className="flex flex-wrap gap-2">
                  <input type="hidden" name="booking" value={b.id} />
                  <input name="km" required type="number" min={b.start_km ?? 0} placeholder={`${tr("Kilométrage au retour (départ", "Mileage on return (start")} ${b.start_km ?? "—"})`} aria-label={tr("Kilométrage au retour", "Mileage on return")} className={`${field} min-w-0 flex-1 basis-52`} />
                  <input name="note" placeholder={tr("État au retour", "Condition on return")} aria-label={tr("État au retour", "Condition on return")} className={`${field} min-w-0 flex-1 basis-52`} />
                  <button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Véhicule rendu, tout va bien", "Vehicle returned, all good")}</button>
                </form>
                <form action={openDispute} className="flex flex-wrap gap-2">
                  <input type="hidden" name="booking" value={b.id} /><input type="hidden" name="from" value="loueur" />
                  <input name="note" required minLength={5} placeholder={tr("Dommage, véhicule non rendu…", "Damage, vehicle not returned…")} aria-label={tr("Décrivez le problème", "Describe the problem")} className={`${field} min-w-0 flex-1 basis-52`} />
                  <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">{tr("Signaler un problème", "Report a problem")}</button>
                </form>
              </>
            )}
          </section>
        );
      })}

      {past.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{tr("Mes gains ce mois", "My earnings this month")}</h2>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">{[[tr("Reçu, commission déduite", "Received, after commission"), fcfa(sum("net_fcfa"))], [tr("Dédommagements", "Compensation"), fcfa(sum("deposit_kept_fcfa"))], [tr("Commission Transvia", "Transvia commission"), fcfa(sum("commission_fcfa"))], [tr("Jours loués", "Days rented"), String(statement.filter((r) => r.status === "terminee").reduce((n, r) => n + r.days, 0))]].map(([l, v]) => <div key={tx(l)} className="rounded bg-sand p-2"><p className="text-xs">{tx(l)}</p><p className="font-extrabold">{v}</p></div>)}</div>
          <form action="/location/loueur/releve" className="flex flex-wrap items-end gap-2"><label>{tr("Mois", "Month")}<input name="mois" type="month" required defaultValue={dayPlus(0).slice(0, 7)} className="ms-2 rounded border px-2 py-2" /></label><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Télécharger le relevé (Excel)", "Download the statement (Excel)")}</button></form>
        </section>
      )}

      {cars.length > 0 && <h2 className="font-bold">{tr("Mes véhicules (", "My vehicles (")}{cars.length})</h2>}
      {cars.map((v) => (
        <section key={v.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <p className="font-bold">{v.model} <span className="text-sm font-normal">· {v.plate} · {tx(RENTAL_KIND_LABELS[v.kind])} · {v.area}, {v.city}</span></p>
          <p className="text-sm font-bold">{tx(RENTAL_LISTING_LABELS[v.status])}{v.status === "publiee" && !v.available ? tr(" (masquée : indisponible)", " (hidden: unavailable)") : ""}</p>
          {v.reason && <p className="text-sm text-red-700">{tr("Motif :", "Reason:")} {v.reason}{tr(". Corrigez puis renvoyez l'annonce ci-dessous avec la même plaque.", ". Correct it, then send the listing again below with the same number plate.")}</p>}
          <RentalPhotos title={tr("Photos de l'annonce, 6 au maximum", "Listing photos, 6 maximum")} photos={photosOf(v.id)} alt={v.model} add={photosOf(v.id).length < 6 ? v.id : undefined} removable="loueur" />
          <VehicleDocuments vehicleId={v.id} docs={docs} />
          {v.status !== "refusee" && (
            <form action={updateRentalVehicle} className="flex flex-wrap items-end gap-2 text-sm">
              <input type="hidden" name="vehicle" value={v.id} />
              <label>{tr("Prix par jour", "Price per day")}<input name="price" type="number" required min={5000} max={1000000} defaultValue={v.price_day_fcfa} className="mt-1 block w-32 rounded border px-2 py-1" /></label>
              <label>{tr("Caution", "Deposit")}<input name="deposit" type="number" required min={0} max={5000000} defaultValue={v.deposit_fcfa} className="mt-1 block w-32 rounded border px-2 py-1" /></label>
              <label className="py-1"><input name="available" type="checkbox" defaultChecked={v.available} className="me-1" />{tr("Disponible", "Available")}</label>
              <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
            </form>
          )}
          <details className="text-sm"><summary className="cursor-pointer font-semibold text-red-700">{tr("Retirer cette annonce pour de bon", "Remove this listing for good")}</summary>
            <form action={retireVehicle} className="mt-2 space-y-2 rounded bg-red-50 p-3"><input type="hidden" name="vehicle" value={v.id} /><p>{tr("L'annonce disparaît et ne peut pas être rouverte. Pour une pause, décochez plutôt « Disponible ».", "The listing disappears and cannot be reopened. For a break, untick “Available” instead.")}</p><button className="rounded bg-red-600 px-3 py-2 font-bold text-white" type="submit">{tr("Confirmer le retrait", "Confirm the removal")}</button></form>
          </details>
        </section>
      ))}

      {hasRole && (
        <form action={addRentalVehicle} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">{tr("Publier un véhicule", "Publish a vehicle")}</h2>
          <div className="grid gap-2 sm:grid-cols-2">
            <select name="kind" aria-label={tr("Type de véhicule", "Type of vehicle")} className={field}>{Object.entries(RENTAL_KIND_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
            <input name="plate" required placeholder={tr("Plaque", "Number plate")} aria-label={tr("Plaque", "Number plate")} className={field} />
            <input name="model" required placeholder={tr("Marque et modèle", "Make and model")} aria-label={tr("Marque et modèle", "Make and model")} className={field} />
            <select name="city" aria-label={tr("Ville", "City")} className={field}><CityOptions places={places} /></select>
            <input name="area" required placeholder={tr("Quartier de remise", "Handover area")} aria-label={tr("Quartier de remise", "Handover area")} className={field} />
            <input name="description" placeholder={tr("Description (climatisation, places…)", "Description (air conditioning, seats…)")} aria-label={tr("Description", "Description")} className={field} />
            <input name="price" type="number" required min={5000} max={1000000} placeholder={tr("Prix par jour (FCFA)", "Price per day (FCFA)")} aria-label={tr("Prix par jour", "Price per day")} className={field} />
            <input name="deposit" type="number" required min={0} max={5000000} placeholder={tr("Caution (FCFA)", "Deposit (FCFA)")} aria-label={tr("Caution", "Deposit")} className={field} />
          </div>
          <label className="block text-sm"><input type="checkbox" name="self_drive" defaultChecked className="me-2" />{tr("Proposer sans chauffeur (avec caution)", "Offer without driver (with a deposit)")}</label>
          <div className="flex flex-wrap items-center gap-2 text-sm">
            <label><input type="checkbox" name="with_driver" className="me-2" />{tr("Proposer avec chauffeur, supplément par jour :", "Offer with driver, extra charge per day:")}</label>
            <input name="driver_fee" type="number" min={0} max={200000} placeholder="FCFA" aria-label={tr("Supplément chauffeur", "Driver charge")} className="w-28 rounded border px-2 py-1" />
          </div>
          <label className="block text-sm"><input type="checkbox" name="professional" className="me-2" />{tr("Je suis un loueur professionnel", "I am a professional rental company")}</label>
          <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Envoyer à la validation", "Send for approval")}</button>
        </form>
      )}

      {past.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">{tr("Historique ·", "History ·")} {fcfa(revenue)} {tr("reçus", "received")}</h2>
          {past.map((b) => (
            <div key={b.id} className="border-t pt-2 text-sm">
              <p>{car(b.vehicle_id)?.model} · {fmtDay(b.start_date)} {tr("au", "to")} {fmtDay(b.end_date)} · {tx(RENTAL_STATUS_LABELS[b.status])} · <b>{fcfa(b.owner_net_fcfa)}</b>{b.deposit_kept_fcfa > 0 ? ` + ${fcfa(b.deposit_kept_fcfa)} ${tr("de dédommagement", "compensation")}` : ""}</p>
              {b.decision_note && <p>{tr("Décision Transvia :", "Transvia's decision:")} {b.decision_note}</p>}
              {b.status === "terminee" && !b.renter_stars && (
                <form action={rateRental} className="mt-1 flex items-center gap-2"><input type="hidden" name="booking" value={b.id} /><input type="hidden" name="from" value="loueur" />
                  <select name="stars" defaultValue="5" aria-label={tr("Note", "Rating")} className="rounded border px-2 py-1">{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n}/5</option>)}</select>
                  <button className="rounded border px-2 py-1 font-bold" type="submit">{tr("Noter le locataire", "Rate the renter")}</button></form>
              )}
            </div>
          ))}
        </section>
      )}
    </div>
  );
}
