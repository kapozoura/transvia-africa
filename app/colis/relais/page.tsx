import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import CodeFromQr from "@/components/CodeFromQr";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import TicketScanner from "@/components/TicketScanner";
import { RELAY_STATUS } from "@/lib/colis";
import SignaturePad from "@/components/SignaturePad";
import { createClient } from "@/lib/supabase/server";
import { ROLE_STATUS, VTC_ZONES } from "@/lib/roles";
import { giveBack, handOver, openRelay, relayDeliver, relayReceive, saveRelay } from "../actions";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Point relais — Transvia Africa" };

type P = { leg_id: string; parcel_id: string; ref: string; kind: string; leg_status: string; parcel_status: string; place: string; here: boolean; who: string; weight_kg: number; departs_at: string; courier: string | null; since: string };

export default async function RelayPage({ searchParams }: { searchParams: { ref?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: role }, { data: relay }, { data }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "point_relais").maybeSingle(),
    supabase.from("colis_relays").select("name, city, zone, address, hours, phone, status, reason, active").eq("owner_id", user!.id).maybeSingle(),
    supabase.rpc("colis_relay_parcels"),
  ]);
  const active = role?.status === "actif";
  const all = ((data ?? []) as P[]).sort((a, b) => Number(b.ref === searchParams.ref) - Number(a.ref === searchParams.ref));
  const here = all.filter((p) => p.here);
  const coming = all.filter((p) => !p.here && (p.kind === "collecte" ? p.leg_status === "attente" : ["prise", "recupere"].includes(p.leg_status)));
  const photos = new Map(await Promise.all(here.map(async (p) => [p.ref, ((await supabase.rpc("colis_photo_list", { p_parcel: p.parcel_id })).data ?? []) as Photo[]] as const)));
  const input = "rounded border px-2 py-2";
  const card = (ref: string) => `space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm ${ref === searchParams.ref ? "border-2 border-amber" : ""}`;

  return (
    <div className="space-y-5">
      {relay && <AutoRefresh seconds={30} />}
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{relay?.name ?? tr("Point relais", "Pick-up point")}</h1><Link href="/colis/reclamations" className="text-sm font-semibold underline">{tr("Réclamations", "Claims")}</Link><Link href="/colis" className="text-sm font-semibold underline">{tr("Colis", "Parcels")}</Link></div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.ref && <CodeFromQr parcel={searchParams.ref.toUpperCase()} />}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {!active && <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Vous avez un commerce ? Recevez et remettez des colis : 200 FCFA par colis. Le rôle « Point relais » n'est pas actif (", "Do you have a shop? Receive and hand over parcels: 200 FCFA per parcel. The “Pick-up point” role is not active (")}{role ? tx(ROLE_STATUS[role.status]) : tr("non demandé", "not requested")}{tr("). Demandez-le depuis", "). Request it from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link>.</p>}

      {relay && (
        <form action={openRelay} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <span><b>{tx(RELAY_STATUS[relay.status])}</b>{relay.reason ? ` : ${relay.reason}` : ""} · {relay.active ? tr("accepte les nouveaux colis", "accepts new parcels") : tr("fermé aux nouveaux colis", "closed to new parcels")}</span>
          <button name="active" value={relay.active ? "non" : "oui"} className="rounded border px-3 py-1 font-bold">{relay.active ? tr("Suspendre", "Pause") : tr("Rouvrir", "Reopen")}</button>
        </form>
      )}

      {relay?.status === "publie" && <TicketScanner kind="colis" />}
      {here.length > 0 && <h2 className="font-bold">{tr("Chez vous (", "At your place (")}{here.length})</h2>}
      {here.map((p) => (
        <div key={p.ref} className={card(p.ref)}>
          <p className="text-base font-bold">{p.ref} <span className="text-sm font-normal">· {p.weight_kg} {tr("kg · depuis le", "kg · since")} {fmtDate(p.since)}</span></p>
          {p.parcel_status === "annule" ? (
            <><p>{tr("Envoi annulé : à rendre à", "Shipment cancelled: return it to")} {p.who} {tr("contre son code.", "against their code.")}</p><form action={giveBack} className="flex flex-wrap gap-2"><input type="hidden" name="from" value="relais" /><input type="hidden" name="ref" value={p.ref} /><input name="otp" required inputMode="numeric" maxLength={6} aria-label={tr("Code de l'expéditeur", "Sender's code")} placeholder={tr("Code de l'expéditeur", "Sender's code")} className={input} /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Colis rendu", "Parcel returned")}</button></form></>
          ) : p.kind === "collecte" ? (
            p.leg_status === "prise" ? <form action={handOver}><input type="hidden" name="from" value="relais" /><input type="hidden" name="leg" value={p.leg_id} /><button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Remettre au coursier", "Hand to the courier")} {p.courier}</button></form> : <p>{tr("En attente d'un coursier. Départ de l'autocar :", "Waiting for a courier. Coach departure:")} {fmtDate(p.departs_at)}.</p>
          ) : (
            <form action={relayDeliver} className="flex flex-wrap items-center gap-2"><input type="hidden" name="ref" value={p.ref} /><span>{tr("Pour", "For")} <b>{p.who}</b></span><input name="otp" required inputMode="numeric" maxLength={6} aria-label={tr("Code du destinataire", "Recipient's code")} placeholder={tr("Code du destinataire", "Recipient's code")} className={input} /><SignaturePad signer={p.who} /><button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Colis remis", "Parcel handed over")}</button></form>
          )}
          <ColisPhotos parcelId={p.parcel_id} photos={photos.get(p.ref) ?? []} />
        </div>
      ))}
      {coming.length > 0 && <h2 className="font-bold">{tr("Attendus (", "Expected (")}{coming.length})</h2>}
      {coming.map((p) => (
        <form key={p.ref} action={relayReceive} className={card(p.ref)}>
          <input type="hidden" name="ref" value={p.ref} />
          <p><b>{p.ref}</b> · {p.weight_kg} kg · {p.kind === "collecte" ? `${tr("déposé par", "dropped by")} ${p.who}${tr(", au moins 3 h avant le", ", at least 3 h before")} ${fmtDate(p.departs_at)}` : `${tr("apporté par", "brought by")} ${p.courier}${tr(", pour", ", for")} ${p.who}`}</p>
          {(p.kind === "collecte" || p.leg_status === "recupere") && (
            <div className="flex flex-wrap gap-2">{p.kind === "collecte" && <input name="weight" required inputMode="decimal" aria-label={tr("Poids pesé en kg", "Weight in kg")} placeholder={tr("Poids pesé (kg)", "Weight (kg)")} className={`${input} w-36`} />}<button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Colis reçu", "Parcel received")}</button></div>
          )}
        </form>
      ))}
      {relay?.status === "publie" && all.length === 0 && <p className="text-sm text-navy/70">{tr("Aucun colis pour le moment.", "No parcel for now.")}</p>}

      {active && (
        <details open={!relay || relay.status === "refuse"} className="rounded-xl bg-white p-4 text-sm shadow-sm">
          <summary className="cursor-pointer font-bold">{tr("Ma fiche", "My details")}</summary>
          <form action={saveRelay} className="mt-2 grid gap-2 sm:grid-cols-2">
            <label>{tr("Nom", "Name")}<input name="name" required minLength={2} maxLength={60} defaultValue={relay?.name} className={`${input} mt-1 block w-full`} /></label>
            <label>{tr("Ville", "City")}<select name="city" defaultValue={relay?.city ?? "Abidjan"} className={`${input} mt-1 block w-full`}><CityOptions places={places} /></select></label>
            <label>{tr("Quartier à Abidjan", "Area in Abidjan")}<select name="zone" defaultValue={relay?.zone} className={`${input} mt-1 block w-full`}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label>
            <label>{tr("Quartier dans une autre ville", "Area in another city")}<input name="zone_other" maxLength={60} defaultValue={relay && relay.city !== "Abidjan" ? relay.zone : ""} className={`${input} mt-1 block w-full`} /></label>
            <label>{tr("Adresse", "Address")}<input name="address" required minLength={5} maxLength={200} defaultValue={relay?.address} className={`${input} mt-1 block w-full`} /></label>
            <label>{tr("Horaires", "Opening hours")}<input name="hours" required minLength={3} maxLength={80} defaultValue={relay?.hours} placeholder={tr("Tous les jours, 8 h – 20 h", "Every day, 8 am – 8 pm")} className={`${input} mt-1 block w-full`} /></label>
            <label>{tr("Téléphone", "Phone")}<input name="phone" type="tel" required maxLength={22} defaultValue={relay?.phone} className={`${input} mt-1 block w-full`} /></label>
            <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
          </form>
          <p className="mt-2 text-xs text-navy/70">{tr("Transvia valide la fiche avant de la montrer aux clients. Changer le nom ou l'adresse demande une nouvelle validation.", "Transvia approves the details before showing them to customers. Changing the name or the address needs a new approval.")}</p>
        </details>
      )}
    </div>
  );
}
