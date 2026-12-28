import { acceptMission, addTruck, assignMission, carrierCancel, deliverMission, openClaim, pauseTruck, rateMission, sendOffer, startMission, withdrawOffer } from "@/app/fret/actions";
import { getTr } from "@/lib/langue";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import VehicleDocuments from "@/components/VehicleDocuments";
import type { Doc } from "@/lib/documents";
import { num, type Job, type OpenMission, type Person, type Truck } from "@/lib/fret";
import { FRET_CARGO_LABELS, FRET_CLAIM_LABELS, FRET_STATUS_LABELS, FRET_TRUCK_LABELS } from "@/lib/roles";

const card = "space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm";
const field = "rounded border px-2 py-2";
const navy = "rounded bg-navy px-3 py-2 font-bold text-white";
type Drivers = { id: string; name: string }[];

// Sans chauffeur au choix (chauffeur indépendant), la base prend la personne connectée.
function Crew({ trucks, drivers, truck, driver }: { trucks: { id: string; plate: string }[]; drivers?: Drivers; truck?: string; driver?: string }) {
  const { tr } = getTr();
  return (
    <>
      <select name="truck" aria-label={tr("Camion", "Truck")} defaultValue={truck} className={field}>{trucks.map((t) => <option key={t.id} value={t.id}>{t.plate}</option>)}</select>
      {drivers && <select name="driver" required aria-label={tr("Chauffeur", "Driver")} defaultValue={driver ?? ""} className={field}><option value="" disabled>{tr("Chauffeur…", "Driver…")}</option>{drivers.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}</select>}
    </>
  );
}

export const driverChoices = (people: Person[], me = "Moi-même"): Drivers => people.filter((p) => p.status === "active" && !p.problem).map((p) => ({ id: p.driver_id, name: p.me ? me : p.full_name }));

export function RateForm({ mission, from, who }: { mission: string; from: string; who: string }) {
  const { tr } = getTr();
  return (
    <form action={rateMission} className="flex flex-wrap items-center gap-2">
      <input type="hidden" name="mission" value={mission} /><input type="hidden" name="from" value={from} />
      <select name="stars" defaultValue="5" aria-label={`${tr("Note pour", "Rate")} ${who}`} className={field}>{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n} ★</option>)}</select>
      <input name="comment" maxLength={300} aria-label={tr("Commentaire", "Comment")} placeholder={tr("Commentaire (facultatif)", "Comment (optional)")} className={`min-w-0 flex-1 basis-52 ${field}`} />
      <button className={navy} type="submit">{tr("Noter", "Rate")} {who}</button>
    </form>
  );
}
export function ClaimForm({ mission, from }: { mission: string; from: string }) {
  const { tr, tx } = getTr();
  return (
    <details>
      <summary className="cursor-pointer font-semibold underline">{tr("Signaler un problème", "Report a problem")}</summary>
      <form action={openClaim} className="mt-2 space-y-2">
        <input type="hidden" name="mission" value={mission} /><input type="hidden" name="from" value={from} />
        <select name="kind" aria-label={tr("Motif", "Reason")} className={field}>{Object.entries(FRET_CLAIM_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
        <textarea name="description" required minLength={10} maxLength={1000} rows={3} aria-label={tr("Description", "Description")} placeholder={tr("Expliquez ce qui s'est passé. Ajoutez aussi des photos sur la mission.", "Explain what happened. Add photos to the shipment too.")} className="w-full rounded border px-3 py-2" />
        <button className={navy} type="submit">{tr("Ouvrir un litige", "Open a dispute")}</button>
      </form>
    </details>
  );
}

export function TruckList({ trucks, docs, from, money }: { trucks: Truck[]; docs: Doc[]; from: string; money: boolean }) {
  const { tr, tx, fmtDay, fcfa } = getTr();
  return (
    <section className="space-y-3">
      <h2 className="font-bold">{tr("Mes camions (", "My trucks (")}{trucks.length})</h2>
      {trucks.map((t) => (
        <div key={t.id} className={card}>
          <p className="text-base font-bold">{t.plate} — {t.model} <span className="text-sm font-normal">· {tx(FRET_TRUCK_LABELS[t.truck_type])} · {num(t.volume_m3)} m³ · {num(t.payload_kg)} kg · {!t.approved ? tr("En attente d'approbation Transvia", "Waiting for Transvia's approval") : t.paused ? tr("Immobilisé", "Out of service") : tr("En service", "In service")}</span></p>
          {t.approved && !t.paused && t.problem && <p className="font-semibold text-red-700">{tx(t.problem)}</p>}
          {(t.loads ?? []).map((l) => (
            <p key={l.origin + l.destination + l.date} className="rounded bg-sand p-2"><b>{l.origin} → {l.destination}</b>, {l.started ? tr("en route depuis le", "on the way since") : tr("enlèvement le", "pick-up on")} {fmtDay(l.date)} · {l.missions} {tr("mission(s) ·", "job(s) ·")} {l.started ? "" : `${tr("il reste", "left:")} ${num(l.left_m3)} ${tr("m³ et", "m³ and")} ${num(l.left_kg)} kg · `}{tr("libre vers le", "free around")} {fmtDay(l.free_on)}</p>
          ))}
          {money && t.missions + Number(t.gross_fcfa) > 0 && <p>{tr("Ce mois :", "This month:")} {t.missions} {tr("livraison(s),", "delivery(ies),")} {num(t.km)} {tr("km · encaissé", "km · collected")} {fcfa(t.gross_fcfa)} · {tr("commission", "commission")} {fcfa(t.commission_fcfa)} · {tr("net", "net")} <b>{fcfa(t.net_fcfa)}</b></p>}
          {t.approved && <form action={pauseTruck}><input type="hidden" name="truck" value={t.id} /><input type="hidden" name="from" value={from} /><button name="paused" value={t.paused ? "non" : "oui"} className="font-semibold underline">{t.paused ? tr("Remettre en service", "Put back in service") : tr("Immobiliser (panne, entretien)", "Take out of service (breakdown, maintenance)")}</button></form>}
          <VehicleDocuments vehicleId={t.id} docs={docs} />
        </div>
      ))}
      <form action={addTruck} className="flex flex-wrap gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <input type="hidden" name="from" value={from} />
        <input name="plate" required aria-label={tr("Plaque", "Number plate")} placeholder={tr("Plaque", "Number plate")} className={field} />
        <input name="model" required aria-label={tr("Modèle", "Model")} placeholder={tr("Modèle", "Model")} className={field} />
        <select name="truck_type" aria-label={tr("Type de camion", "Type of truck")} className={field}>{Object.entries(FRET_TRUCK_LABELS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select>
        <input name="volume" required inputMode="decimal" aria-label={tr("Volume en m³", "Volume in m³")} placeholder={tr("Volume m³", "Volume m³")} className={`w-28 ${field}`} />
        <input name="payload" required type="number" min={500} max={60000} aria-label={tr("Charge utile en kg", "Payload in kg")} placeholder={tr("Charge utile kg", "Payload kg")} className={`w-36 ${field}`} />
        <button className={navy} type="submit">{tr("Ajouter un camion", "Add a truck")}</button>
      </form>
    </section>
  );
}

export function OpenList({ missions, from, drivers }: { missions: OpenMission[]; from: string; drivers?: Drivers }) {
  const { tr, tx, fmtDay, starsText, fcfa } = getTr();
  return (
    <section className="space-y-3">
      <h2 className="font-bold">{tr("Demandes à prendre (", "Requests available (")}{missions.length})</h2>
      {missions.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune demande pour vos camions disponibles en ce moment. Vous serez prévenu dès qu'il y en a une.", "No request for your available trucks at the moment. You will be notified as soon as there is one.")}</p>}
      {drivers && drivers.length === 0 && missions.length > 0 && <p className="rounded bg-amber/20 p-3 text-sm font-semibold">{tr("Ajoutez d'abord un chauffeur à votre flotte.", "Add a driver to your fleet first.")}</p>}
      {missions.map((o) => (
        <div key={o.id} className={`${card} ${o.back ? "border-2 border-green-600" : ""}`}>
          {o.back && <p className="font-bold text-green-700">{o.back === "retour" ? tr("Retour chargé : ne rentrez pas à vide", "Return load: do not drive back empty") : tr("Part de la ville où votre camion arrive", "Leaves from the city where your truck arrives")}</p>}
          <p className="text-base font-bold">{o.origin} → {o.destination} · {o.km} km · {o.offers_mode ? `${tr("prix indicatif", "guide price")} ${fcfa(o.price_fcfa)}` : <span className="text-green-700">{tr("vous recevez", "you receive")} {fcfa(o.net_fcfa)}</span>}</p>
          <p>{o.description} ({tx(FRET_CARGO_LABELS[o.cargo_type])}) · {num(o.weight_kg)} kg · {num(o.volume_m3)} m³ · {tx(FRET_TRUCK_LABELS[o.truck_type])} {tr("· enlèvement le", "· pick-up on")} {fmtDay(o.pickup_date)}</p>
          <p className="text-navy/70">{o.pickup_address} → {o.delivery_address} {tr("· client :", "· customer:")} {starsText(o.client_stars, o.client_ratings)}</p>
          <form action={o.offers_mode ? sendOffer : acceptMission} className="flex flex-wrap items-center gap-2">
            <input type="hidden" name="mission" value={o.id} /><input type="hidden" name="from" value={from} />
            <Crew trucks={o.trucks} drivers={drivers} />
            {o.offers_mode && (
              <>
                <label>{tr("Votre prix", "Your price")} <input name="price" type="number" required min={Math.ceil(o.price_fcfa * 0.7)} max={Math.floor(o.price_fcfa * 1.3)} defaultValue={o.my_price ?? o.price_fcfa} className={`w-32 ${field}`} /> FCFA</label>
                <input name="note" maxLength={300} aria-label={tr("Message au client", "Message to the customer")} placeholder={tr("Message au client (facultatif)", "Message to the customer (optional)")} className={`min-w-0 flex-1 basis-52 ${field}`} />
              </>
            )}
            <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{!o.offers_mode ? tr("Accepter", "Accept") : o.my_price ? tr("Modifier mon offre", "Change my offer") : tr("Envoyer mon offre", "Send my offer")}</button>
          </form>
          {o.offers_mode && <p className="text-xs text-navy/70">{tr("Prix entre", "Price between")} {fcfa(Math.ceil(o.price_fcfa * 0.7))} {tr("et", "and")} {fcfa(Math.floor(o.price_fcfa * 1.3))}{tr(", commission de 8 % à déduire. Le client compare les offres et choisit.", ", 8% commission to deduct. The customer compares the offers and chooses.")}</p>}
          {o.my_price && <form action={withdrawOffer} className="flex flex-wrap items-center gap-2"><input type="hidden" name="mission" value={o.id} /><input type="hidden" name="from" value={from} /><span>{tr("Offre envoyée :", "Offer sent:")} <b>{fcfa(o.my_price)}</b></span><button className="font-semibold underline" type="submit">{tr("Retirer", "Withdraw")}</button></form>}
        </div>
      ))}
    </section>
  );
}

export function JobCard({ m, from, photos, trucks, drivers }: { m: Job; from: string; photos: Photo[]; trucks?: Truck[]; drivers?: Drivers }) {
  const { tr, tx, fmtDay, fcfa } = getTr();
  const active = m.status === "acceptee" || m.status === "en_cours";
  const who = <><input type="hidden" name="mission" value={m.id} /><input type="hidden" name="from" value={from} /></>;
  return (
    <section className={`${card} ${active ? "border-2 border-amber" : ""}`}>
      <p className="font-bold text-amber-700">{tx(FRET_STATUS_LABELS[m.status])}{m.held ? tr(" · argent gardé : litige du client", " · money held: customer's dispute") : ""}{m.end_reason === "manquee" ? tr(" · enlèvement jamais fait", " · never picked up") : ""}</p>
      <p className="text-base font-bold">{m.origin} → {m.destination} <span className="text-sm font-normal">· {m.description} · {num(m.measured_weight_kg ?? m.weight_kg)} kg · {num(m.volume_m3)} m³ · {m.ref}</span></p>
      <p>{m.plate} {tr("· conduit par", "· driven by")} {m.i_drive ? tr("vous", "you") : m.driver}{m.fleet ? ` ${tr("pour", "for")} ${m.fleet}` : ""}{m.net_fcfa !== null ? <> · {tr("net", "net")} <b>{fcfa(m.net_fcfa)}</b></> : ""}</p>
      {active && (
        <p>{tr("Enlèvement le", "Pick-up on")} {fmtDay(m.pickup_date)} : {m.pickup_address}{tr(", chez", ", from")} {m.client}{m.client_phone ? <> (<a href={`tel:${m.client_phone}`} className="underline">{m.client_phone}</a>)</> : ""}<br />
          {tr("Livraison :", "Delivery:")} {m.delivery_address}{tr(", à", ", to")} {m.recipient_name}{m.recipient_phone ? <> (<a href={`tel:${m.recipient_phone}`} className="underline">{m.recipient_phone}</a>)</> : ""}</p>
      )}
      {m.status === "acceptee" && (
        <>
          <form action={startMission} className="flex flex-wrap gap-2">{who}
            <input name="measured" required type="number" min={1} aria-label={tr("Poids constaté en kg", "Weight found in kg")} placeholder={tr("Poids constaté (kg)", "Weight found (kg)")} className={field} />
            <button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Enlever et partir", "Pick up and leave")}</button>
          </form>
          {m.i_carry && trucks && drivers && (
            <form action={assignMission} className="flex flex-wrap items-center gap-2">{who}
              <Crew trucks={trucks.filter((t) => t.truck_type === m.truck_type && t.approved && !t.paused)} drivers={drivers} truck={m.truck_id} driver={m.driver_id} />
              <button className="rounded border border-navy px-3 py-2 font-bold" type="submit">{tr("Changer", "Change")}</button>
            </form>
          )}
          {m.i_carry && <form action={carrierCancel}>{who}<button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">{tr("Me désister", "Withdraw")}</button></form>}
        </>
      )}
      {m.status === "en_cours" && (
        <form action={deliverMission} className="flex flex-wrap gap-2">{who}
          <input name="otp" required inputMode="numeric" maxLength={6} aria-label={tr("Code de livraison", "Delivery code")} placeholder={tr("Code du destinataire", "Recipient's code")} className={field} />
          <button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Confirmer la livraison", "Confirm the delivery")}</button>
        </form>
      )}
      <ColisPhotos service="fret" parcelId={m.id} photos={photos} />
      {m.status === "livree" && (m.rated ? <p>{tr("Client noté :", "Customer rated:")} {m.rated} ★</p> : <RateForm mission={m.id} from={from} who={tr("le client", "the customer")} />)}
      {m.claim_open ? <p className="font-semibold">{tr("Votre litige est en cours d'examen.", "Your dispute is being reviewed.")}</p> : m.can_claim && <ClaimForm mission={m.id} from={from} />}
    </section>
  );
}
