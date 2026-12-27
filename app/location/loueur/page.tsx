import Link from "next/link";
import VehicleDocuments from "@/components/VehicleDocuments";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import RentalPhotos, { type RentalPhoto } from "@/components/RentalPhotos";
import { CITIES, RENTAL_KIND_LABELS, RENTAL_LISTING_LABELS, RENTAL_STATUS_LABELS, dayPlus, fcfa, fmtDay } from "@/lib/roles";
import { acceptRental, addRentalVehicle, cancelRental, confirmReturn, handoverRental, openDispute, rateRental, retireVehicle, updateRentalVehicle } from "../actions";

export const dynamic = "force-dynamic";

export default async function LoueurPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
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
        <h1 className="text-2xl font-extrabold">Espace loueur</h1>
        <Link href="/location" className="text-sm font-semibold underline">Louer un véhicule</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {!hasRole && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">Le rôle « Loueur de véhicules » n&apos;est pas actif. Demandez-le depuis <Link href="/compte" className="underline">Mon compte</Link> ; l&apos;équipe Transvia le valide après vérification.</p>
      )}

      {open.length > 0 && <h2 className="font-bold">Demandes et locations en cours ({open.length})</h2>}
      {open.map((b) => {
        const c = contacts.get(b.id);
        return (
          <section key={b.id} className="space-y-2 rounded-xl border-2 border-amber bg-white p-4 shadow-sm">
            <p className="font-bold">{car(b.vehicle_id)?.model} ({car(b.vehicle_id)?.plate}) <span className="text-sm font-normal">· du {fmtDay(b.start_date)} au {fmtDay(b.end_date)} · {b.ref}</span></p>
            <p className="text-sm">{b.with_driver ? "Avec chauffeur" : `Sans chauffeur · permis ${b.license_number}`} · vous gagnez <b>{fcfa(b.rental_fcfa - Math.round(b.rental_fcfa * 0.1))}</b>{b.deposit_fcfa > 0 ? ` · caution bloquée ${fcfa(b.deposit_fcfa)}` : ""}</p>
            <p className="text-sm font-bold">{b.status === "demandee" ? "Nouvelle demande : répondez sous 24 h" : RENTAL_STATUS_LABELS[b.status]}</p>
            {c && <p className="text-sm">Locataire : <b>{c.full_name}</b>{c.phone ? <> · <a href={`tel:${c.phone}`} className="underline">{c.phone}</a></> : null}</p>}
            {["acceptee", "en_cours", "litige", "terminee"].includes(b.status) && (
              <div className="space-y-2 rounded border p-3">
                <RentalPhotos title="État des lieux au départ" photos={photosOf(b.id, "depart")} alt="État au départ" add={["acceptee", "en_cours"].includes(b.status) ? b.id : undefined} step="depart" />
                {b.status !== "acceptee" && <RentalPhotos title="État des lieux au retour" photos={photosOf(b.id, "retour")} alt="État au retour" add={["en_cours", "litige"].includes(b.status) ? b.id : undefined} step="retour" />}
                {b.status !== "terminee" && <p className="text-xs text-navy/60">Photographiez les quatre côtés, l&apos;intérieur et le compteur. Les photos servent de preuve en cas de problème : elles ne s&apos;effacent pas.</p>}
              </div>
            )}
            {b.dispute_note && <p className="text-sm">Problème signalé : {b.dispute_note}</p>}
            {b.status === "demandee" && (
              <div className="flex gap-2">
                <form action={acceptRental}><input type="hidden" name="booking" value={b.id} /><button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">Accepter</button></form>
                <form action={cancelRental}><input type="hidden" name="booking" value={b.id} /><input type="hidden" name="from" value="loueur" /><button className="rounded border border-red-600 px-4 py-2 font-bold text-red-700" type="submit">Refuser</button></form>
              </div>
            )}
            {b.status === "acceptee" && (
              <>
                <form action={handoverRental} className="grid gap-2 sm:grid-cols-3">
                  <input type="hidden" name="booking" value={b.id} />
                  <input name="code" required inputMode="numeric" maxLength={6} placeholder="Code du locataire" aria-label="Code du locataire" className={field} />
                  <input name="km" required type="number" min={0} placeholder="Kilométrage au départ" aria-label="Kilométrage au départ" className={field} />
                  <input name="note" placeholder="État, carburant…" aria-label="État au départ" className={field} />
                  <button className="rounded bg-green-600 px-4 py-2 font-bold text-white sm:col-span-3" type="submit">Remettre le véhicule</button>
                </form>
                <form action={cancelRental}><input type="hidden" name="booking" value={b.id} /><input type="hidden" name="from" value="loueur" /><button className="rounded border border-red-600 px-3 py-1 text-xs font-bold text-red-700" type="submit">Annuler (le locataire est remboursé intégralement)</button></form>
              </>
            )}
            {b.status === "en_cours" && (
              <>
                {b.return_declared_at && <p className="rounded bg-amber/20 p-2 text-sm font-semibold">Le locataire déclare avoir rendu le véhicule. Sans réponse de votre part sous 48 h, la caution lui est rendue.</p>}
                <form action={confirmReturn} className="flex flex-wrap gap-2">
                  <input type="hidden" name="booking" value={b.id} />
                  <input name="km" required type="number" min={b.start_km ?? 0} placeholder={`Kilométrage au retour (départ ${b.start_km})`} aria-label="Kilométrage au retour" className={`${field} min-w-0 flex-1`} />
                  <input name="note" placeholder="État au retour" aria-label="État au retour" className={`${field} min-w-0 flex-1`} />
                  <button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">Véhicule rendu, tout va bien</button>
                </form>
                <form action={openDispute} className="flex flex-wrap gap-2">
                  <input type="hidden" name="booking" value={b.id} /><input type="hidden" name="from" value="loueur" />
                  <input name="note" required minLength={5} placeholder="Dommage, véhicule non rendu…" aria-label="Décrivez le problème" className={`${field} min-w-0 flex-1`} />
                  <button className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700" type="submit">Signaler un problème</button>
                </form>
              </>
            )}
          </section>
        );
      })}

      {past.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">Mes gains ce mois</h2>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">{[["Reçu, commission déduite", fcfa(sum("net_fcfa"))], ["Dédommagements", fcfa(sum("deposit_kept_fcfa"))], ["Commission Transvia", fcfa(sum("commission_fcfa"))], ["Jours loués", String(statement.filter((r) => r.status === "terminee").reduce((n, r) => n + r.days, 0))]].map(([l, v]) => <div key={l} className="rounded bg-sand p-2"><p className="text-xs">{l}</p><p className="font-extrabold">{v}</p></div>)}</div>
          <form action="/location/loueur/releve" className="flex flex-wrap items-end gap-2"><label>Mois<input name="mois" type="month" required defaultValue={dayPlus(0).slice(0, 7)} className="ml-2 rounded border px-2 py-2" /></label><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">Télécharger le relevé (Excel)</button></form>
        </section>
      )}

      {cars.length > 0 && <h2 className="font-bold">Mes véhicules ({cars.length})</h2>}
      {cars.map((v) => (
        <section key={v.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <p className="font-bold">{v.model} <span className="text-sm font-normal">· {v.plate} · {RENTAL_KIND_LABELS[v.kind]} · {v.area}, {v.city}</span></p>
          <p className="text-sm font-bold">{RENTAL_LISTING_LABELS[v.status]}{v.status === "publiee" && !v.available ? " (masquée : indisponible)" : ""}</p>
          {v.reason && <p className="text-sm text-red-700">Motif : {v.reason}. Corrigez puis renvoyez l&apos;annonce ci-dessous avec la même plaque.</p>}
          <RentalPhotos title="Photos de l'annonce, 6 au maximum" photos={photosOf(v.id)} alt={v.model} add={photosOf(v.id).length < 6 ? v.id : undefined} removable="loueur" />
          <VehicleDocuments vehicleId={v.id} docs={docs} />
          {v.status !== "refusee" && (
            <form action={updateRentalVehicle} className="flex flex-wrap items-end gap-2 text-sm">
              <input type="hidden" name="vehicle" value={v.id} />
              <label>Prix par jour<input name="price" type="number" required min={5000} max={1000000} defaultValue={v.price_day_fcfa} className="mt-1 block w-32 rounded border px-2 py-1" /></label>
              <label>Caution<input name="deposit" type="number" required min={0} max={5000000} defaultValue={v.deposit_fcfa} className="mt-1 block w-32 rounded border px-2 py-1" /></label>
              <label className="py-1"><input name="available" type="checkbox" defaultChecked={v.available} className="mr-1" />Disponible</label>
              <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">Enregistrer</button>
            </form>
          )}
          <details className="text-sm"><summary className="cursor-pointer font-semibold text-red-700">Retirer cette annonce pour de bon</summary>
            <form action={retireVehicle} className="mt-2 space-y-2 rounded bg-red-50 p-3"><input type="hidden" name="vehicle" value={v.id} /><p>L&apos;annonce disparaît et ne peut pas être rouverte. Pour une pause, décochez plutôt « Disponible ».</p><button className="rounded bg-red-600 px-3 py-2 font-bold text-white" type="submit">Confirmer le retrait</button></form>
          </details>
        </section>
      ))}

      {hasRole && (
        <form action={addRentalVehicle} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">Publier un véhicule</h2>
          <div className="grid gap-2 sm:grid-cols-2">
            <select name="kind" aria-label="Type de véhicule" className={field}>{Object.entries(RENTAL_KIND_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
            <input name="plate" required placeholder="Plaque" aria-label="Plaque" className={field} />
            <input name="model" required placeholder="Marque et modèle" aria-label="Marque et modèle" className={field} />
            <select name="city" aria-label="Ville" className={field}>{CITIES.map((c) => <option key={c}>{c}</option>)}</select>
            <input name="area" required placeholder="Quartier de remise" aria-label="Quartier de remise" className={field} />
            <input name="description" placeholder="Description (climatisation, places…)" aria-label="Description" className={field} />
            <input name="price" type="number" required min={5000} max={1000000} placeholder="Prix par jour (FCFA)" aria-label="Prix par jour" className={field} />
            <input name="deposit" type="number" required min={0} max={5000000} placeholder="Caution (FCFA)" aria-label="Caution" className={field} />
          </div>
          <label className="block text-sm"><input type="checkbox" name="self_drive" defaultChecked className="mr-2" />Proposer sans chauffeur (avec caution)</label>
          <div className="flex flex-wrap items-center gap-2 text-sm">
            <label><input type="checkbox" name="with_driver" className="mr-2" />Proposer avec chauffeur, supplément par jour :</label>
            <input name="driver_fee" type="number" min={0} max={200000} placeholder="FCFA" aria-label="Supplément chauffeur" className="w-28 rounded border px-2 py-1" />
          </div>
          <label className="block text-sm"><input type="checkbox" name="professional" className="mr-2" />Je suis un loueur professionnel</label>
          <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Envoyer à la validation</button>
        </form>
      )}

      {past.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">Historique · {fcfa(revenue)} reçus</h2>
          {past.map((b) => (
            <div key={b.id} className="border-t pt-2 text-sm">
              <p>{car(b.vehicle_id)?.model} · {fmtDay(b.start_date)} au {fmtDay(b.end_date)} · {RENTAL_STATUS_LABELS[b.status]} · <b>{fcfa(b.owner_net_fcfa)}</b>{b.deposit_kept_fcfa > 0 ? ` + ${fcfa(b.deposit_kept_fcfa)} de dédommagement` : ""}</p>
              {b.decision_note && <p>Décision Transvia : {b.decision_note}</p>}
              {b.status === "terminee" && !b.renter_stars && (
                <form action={rateRental} className="mt-1 flex items-center gap-2"><input type="hidden" name="booking" value={b.id} /><input type="hidden" name="from" value="loueur" />
                  <select name="stars" defaultValue="5" aria-label="Note" className="rounded border px-2 py-1">{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n}/5</option>)}</select>
                  <button className="rounded border px-2 py-1 font-bold" type="submit">Noter le locataire</button></form>
              )}
            </div>
          ))}
        </section>
      )}
    </div>
  );
}
