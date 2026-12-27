import { acceptMission, addTruck, assignMission, carrierCancel, deliverMission, openClaim, pauseTruck, rateMission, sendOffer, startMission, withdrawOffer } from "@/app/fret/actions";
import { toEn } from "@/lib/en";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import VehicleDocuments from "@/components/VehicleDocuments";
import type { Doc } from "@/lib/documents";
import { num, starsText, type Job, type OpenMission, type Person, type Truck } from "@/lib/fret";
import { FRET_CARGO_LABELS, FRET_CLAIM_LABELS, FRET_STATUS_LABELS, FRET_TRUCK_LABELS, fcfa, fmtDay } from "@/lib/roles";

const card = "space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm";
const field = "rounded border px-2 py-2";
const navy = "rounded bg-navy px-3 py-2 font-bold text-white";
type Drivers = { id: string; name: string }[];

// Sans chauffeur au choix (chauffeur indépendant), la base prend la personne connectée.
function Crew({ trucks, drivers, truck, driver }: { trucks: { id: string; plate: string }[]; drivers?: Drivers; truck?: string; driver?: string }) {
  return (
    <>
      <select name="truck" aria-label="Camion" defaultValue={truck} className={field}>{trucks.map((t) => <option key={t.id} value={t.id}>{t.plate}</option>)}</select>
      {drivers && <select name="driver" required aria-label="Chauffeur" defaultValue={driver ?? ""} className={field}><option value="" disabled>Chauffeur…</option>{drivers.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}</select>}
    </>
  );
}

export const driverChoices = (people: Person[]): Drivers => people.filter((p) => p.status === "active" && !p.problem).map((p) => ({ id: p.driver_id, name: p.me ? "Moi-même" : p.full_name }));

export function RateForm({ mission, from, who, en = false }: { mission: string; from: string; who: string; en?: boolean }) {
  return (
    <form action={rateMission} className="flex flex-wrap items-center gap-2">
      <input type="hidden" name="mission" value={mission} /><input type="hidden" name="from" value={from} />
      <select name="stars" defaultValue="5" aria-label={en ? `Rate ${who}` : `Note pour ${who}`} className={field}>{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n} ★</option>)}</select>
      <input name="comment" maxLength={300} aria-label={en ? "Comment" : "Commentaire"} placeholder={en ? "Comment (optional)" : "Commentaire (facultatif)"} className={`min-w-0 flex-1 ${field}`} />
      <button className={navy} type="submit">{en ? "Rate" : "Noter"} {who}</button>
    </form>
  );
}
export function ClaimForm({ mission, from, en = false }: { mission: string; from: string; en?: boolean }) {
  return (
    <details>
      <summary className="cursor-pointer font-semibold underline">{en ? "Report a problem" : "Signaler un problème"}</summary>
      <form action={openClaim} className="mt-2 space-y-2">
        <input type="hidden" name="mission" value={mission} /><input type="hidden" name="from" value={from} />
        <select name="kind" aria-label={en ? "Reason" : "Motif"} className={field}>{Object.entries(FRET_CLAIM_LABELS).map(([k, l]) => <option key={k} value={k}>{en ? toEn(l) : l}</option>)}</select>
        <textarea name="description" required minLength={10} maxLength={1000} rows={3} aria-label="Description" placeholder={en ? "Explain what happened. Add photos to the shipment too." : "Expliquez ce qui s'est passé. Ajoutez aussi des photos sur la mission."} className="w-full rounded border px-3 py-2" />
        <button className={navy} type="submit">{en ? "Open a dispute" : "Ouvrir un litige"}</button>
      </form>
    </details>
  );
}

export function TruckList({ trucks, docs, from, money }: { trucks: Truck[]; docs: Doc[]; from: string; money: boolean }) {
  return (
    <section className="space-y-3">
      <h2 className="font-bold">Mes camions ({trucks.length})</h2>
      {trucks.map((t) => (
        <div key={t.id} className={card}>
          <p className="text-base font-bold">{t.plate} — {t.model} <span className="text-sm font-normal">· {FRET_TRUCK_LABELS[t.truck_type]} · {num(t.volume_m3)} m³ · {num(t.payload_kg)} kg · {!t.approved ? "En attente d'approbation Transvia" : t.paused ? "Immobilisé" : "En service"}</span></p>
          {t.approved && !t.paused && t.problem && <p className="font-semibold text-red-700">{t.problem}</p>}
          {(t.loads ?? []).map((l) => (
            <p key={l.origin + l.destination + l.date} className="rounded bg-sand p-2"><b>{l.origin} → {l.destination}</b>, {l.started ? "en route depuis" : "enlèvement"} le {fmtDay(l.date)} · {l.missions} mission(s) · {l.started ? "" : `il reste ${num(l.left_m3)} m³ et ${num(l.left_kg)} kg · `}libre vers le {fmtDay(l.free_on)}</p>
          ))}
          {money && t.missions + Number(t.gross_fcfa) > 0 && <p>Ce mois : {t.missions} livraison(s), {num(t.km)} km · encaissé {fcfa(t.gross_fcfa)} · commission {fcfa(t.commission_fcfa)} · net <b>{fcfa(t.net_fcfa)}</b></p>}
          {t.approved && <form action={pauseTruck}><input type="hidden" name="truck" value={t.id} /><input type="hidden" name="from" value={from} /><button name="paused" value={t.paused ? "non" : "oui"} className="font-semibold underline">{t.paused ? "Remettre en service" : "Immobiliser (panne, entretien)"}</button></form>}
          <VehicleDocuments vehicleId={t.id} docs={docs} />
        </div>
      ))}
      <form action={addTruck} className="flex flex-wrap gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <input type="hidden" name="from" value={from} />
        <input name="plate" required aria-label="Plaque" placeholder="Plaque" className={field} />
        <input name="model" required aria-label="Modèle" placeholder="Modèle" className={field} />
        <select name="truck_type" aria-label="Type de camion" className={field}>{Object.entries(FRET_TRUCK_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
        <input name="volume" required inputMode="decimal" aria-label="Volume en m³" placeholder="Volume m³" className={`w-28 ${field}`} />
        <input name="payload" required type="number" min={500} max={60000} aria-label="Charge utile en kg" placeholder="Charge utile kg" className={`w-36 ${field}`} />
        <button className={navy} type="submit">Ajouter un camion</button>
      </form>
    </section>
  );
}

export function OpenList({ missions, from, drivers }: { missions: OpenMission[]; from: string; drivers?: Drivers }) {
  return (
    <section className="space-y-3">
      <h2 className="font-bold">Demandes à prendre ({missions.length})</h2>
      {missions.length === 0 && <p className="text-sm text-navy/60">Aucune demande pour vos camions disponibles en ce moment. Vous serez prévenu dès qu&apos;il y en a une.</p>}
      {drivers && drivers.length === 0 && missions.length > 0 && <p className="rounded bg-amber/20 p-3 text-sm font-semibold">Ajoutez d&apos;abord un chauffeur à votre flotte.</p>}
      {missions.map((o) => (
        <div key={o.id} className={`${card} ${o.back ? "border-2 border-green-600" : ""}`}>
          {o.back && <p className="font-bold text-green-700">{o.back === "retour" ? "Retour chargé : ne rentrez pas à vide" : "Part de la ville où votre camion arrive"}</p>}
          <p className="text-base font-bold">{o.origin} → {o.destination} · {o.km} km · {o.offers_mode ? `prix indicatif ${fcfa(o.price_fcfa)}` : <span className="text-green-700">vous recevez {fcfa(o.net_fcfa)}</span>}</p>
          <p>{o.description} ({FRET_CARGO_LABELS[o.cargo_type]}) · {num(o.weight_kg)} kg · {num(o.volume_m3)} m³ · {FRET_TRUCK_LABELS[o.truck_type]} · enlèvement le {fmtDay(o.pickup_date)}</p>
          <p className="text-navy/70">{o.pickup_address} → {o.delivery_address} · client : {starsText(o.client_stars, o.client_ratings)}</p>
          <form action={o.offers_mode ? sendOffer : acceptMission} className="flex flex-wrap items-center gap-2">
            <input type="hidden" name="mission" value={o.id} /><input type="hidden" name="from" value={from} />
            <Crew trucks={o.trucks} drivers={drivers} />
            {o.offers_mode && (
              <>
                <label>Votre prix <input name="price" type="number" required min={Math.ceil(o.price_fcfa * 0.7)} max={Math.floor(o.price_fcfa * 1.3)} defaultValue={o.my_price ?? o.price_fcfa} className={`w-32 ${field}`} /> FCFA</label>
                <input name="note" maxLength={300} aria-label="Message au client" placeholder="Message au client (facultatif)" className={`min-w-0 flex-1 ${field}`} />
              </>
            )}
            <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{!o.offers_mode ? "Accepter" : o.my_price ? "Modifier mon offre" : "Envoyer mon offre"}</button>
          </form>
          {o.offers_mode && <p className="text-xs text-navy/60">Prix entre {fcfa(Math.ceil(o.price_fcfa * 0.7))} et {fcfa(Math.floor(o.price_fcfa * 1.3))}, commission de 8 % à déduire. Le client compare les offres et choisit.</p>}
          {o.my_price && <form action={withdrawOffer} className="flex flex-wrap items-center gap-2"><input type="hidden" name="mission" value={o.id} /><input type="hidden" name="from" value={from} /><span>Offre envoyée : <b>{fcfa(o.my_price)}</b></span><button className="font-semibold underline" type="submit">Retirer</button></form>}
        </div>
      ))}
    </section>
  );
}

export function JobCard({ m, from, photos, trucks, drivers }: { m: Job; from: string; photos: Photo[]; trucks?: Truck[]; drivers?: Drivers }) {
  const active = m.status === "acceptee" || m.status === "en_cours";
  const who = <><input type="hidden" name="mission" value={m.id} /><input type="hidden" name="from" value={from} /></>;
  return (
    <section className={`${card} ${active ? "border-2 border-amber" : ""}`}>
      <p className="font-bold text-amber-700">{FRET_STATUS_LABELS[m.status]}{m.held ? " · argent gardé : litige du client" : ""}{m.end_reason === "manquee" ? " · enlèvement jamais fait" : ""}</p>
      <p className="text-base font-bold">{m.origin} → {m.destination} <span className="text-sm font-normal">· {m.description} · {num(m.measured_weight_kg ?? m.weight_kg)} kg · {num(m.volume_m3)} m³ · {m.ref}</span></p>
      <p>{m.plate} · conduit par {m.i_drive ? "vous" : m.driver}{m.fleet ? ` pour ${m.fleet}` : ""}{m.net_fcfa !== null ? <> · net <b>{fcfa(m.net_fcfa)}</b></> : ""}</p>
      {active && (
        <p>Enlèvement le {fmtDay(m.pickup_date)} : {m.pickup_address}, chez {m.client}{m.client_phone ? <> (<a href={`tel:${m.client_phone}`} className="underline">{m.client_phone}</a>)</> : ""}<br />
          Livraison : {m.delivery_address}, à {m.recipient_name}{m.recipient_phone ? <> (<a href={`tel:${m.recipient_phone}`} className="underline">{m.recipient_phone}</a>)</> : ""}</p>
      )}
      {m.status === "acceptee" && (
        <>
          <form action={startMission} className="flex flex-wrap gap-2">{who}
            <input name="measured" required type="number" min={1} aria-label="Poids constaté en kg" placeholder="Poids constaté (kg)" className={field} />
            <button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">Enlever et partir</button>
          </form>
          {m.i_carry && trucks && drivers && (
            <form action={assignMission} className="flex flex-wrap items-center gap-2">{who}
              <Crew trucks={trucks.filter((t) => t.truck_type === m.truck_type && t.approved && !t.paused)} drivers={drivers} truck={m.truck_id} driver={m.driver_id} />
              <button className="rounded border border-navy px-3 py-2 font-bold" type="submit">Changer</button>
            </form>
          )}
          {m.i_carry && <form action={carrierCancel}>{who}<button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">Me désister</button></form>}
        </>
      )}
      {m.status === "en_cours" && (
        <form action={deliverMission} className="flex flex-wrap gap-2">{who}
          <input name="otp" required inputMode="numeric" maxLength={6} aria-label="Code de livraison" placeholder="Code du destinataire" className={field} />
          <button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">Confirmer la livraison</button>
        </form>
      )}
      <ColisPhotos service="fret" parcelId={m.id} photos={photos} />
      {m.status === "livree" && (m.rated ? <p>Client noté : {m.rated} ★</p> : <RateForm mission={m.id} from={from} who="le client" />)}
      {m.claim_open ? <p className="font-semibold">Votre litige est en cours d&apos;examen.</p> : m.can_claim && <ClaimForm mission={m.id} from={from} />}
    </section>
  );
}
