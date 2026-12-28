import DriverLive from "@/components/DriverLive";
import SpotView from "@/components/SpotView";
import type { Place } from "@/lib/carte";
import NotificationPermission from "@/components/NotificationPermission";
import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import { Fragment } from "react";
import AutoRefresh from "@/components/AutoRefresh";
import CodeFromQr from "@/components/CodeFromQr";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import { LEG_FAILURES, VEHICLES } from "@/lib/colis";
import SignaturePad from "@/components/SignaturePad";
import { createClient } from "@/lib/supabase/server";
import { COLIS_SERVICE_LABELS, ROLE_STATUS, VTC_ZONES } from "@/lib/roles";
import { courierOnline, deliverHome, failDelivery, giveBack, pickParcel, saveCourier, takeMission, untakeMission } from "../actions";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Espace coursier — Transvia Africa" };

type Mission = { id: string; kind: string; mode: string; zone: string; weight_kg: number; fragile: boolean; slot_at: string | null; departs_at: string; net_fcfa: number; near: boolean };
type Mine = {
  id: string; parcel_id: string; ref: string; kind: string; mode: string; status: string; zone: string; address: string; landmark: string | null; contact_name: string; contact_phone: string; slot_at: string | null; weight_kg: number; service: string;
  departs_at: string; trip: string; company: string; station: string | null; attempts: number; last_failure: string | null; net_fcfa: number | null; arrival_state: string | null; to_return: boolean; round_day: string | null;
};
type Job = { company: string; phone: string | null; city: string; plate: string; active: boolean; problem: string | null };
type Stat = { period: string; missions: number; net_fcfa: number; failed: number };

export default async function CourierPage({ searchParams }: { searchParams: { ref?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fmtDay, fmtSlot, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: role }, { data: me }, { data: open }, { data: mineRows }, { data: stats }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "coursier").maybeSingle(),
    supabase.from("colis_couriers").select("city, zone, vehicle, plate, online").eq("profile_id", user!.id).maybeSingle(),
    supabase.rpc("colis_missions"), supabase.rpc("colis_my_missions"), supabase.rpc("colis_courier_stats"),
  ]);
  const job = (((await supabase.rpc("colis_my_job")).data ?? []) as Job[])[0];
  const active = role?.status === "actif";
  const mine = ((mineRows ?? []) as Mine[]).sort((a, b) => Number(b.ref === searchParams.ref) - Number(a.ref === searchParams.ref));
  const points = mine.length ? ((await supabase.rpc("points_get", { p_legs: mine.map((m) => m.id), p_trips: [] })).data ?? []) as Place[] : [];
  const held = mine.filter((m) => ["recupere", "retour"].includes(m.status));
  const photos = new Map(await Promise.all(mine.map(async (m) => [m.id, ((await supabase.rpc("colis_photo_list", { p_parcel: m.parcel_id })).data ?? []) as Photo[]] as const)));
  const load = mine.filter((m) => !m.to_return).reduce((t, m) => t + Number(m.weight_kg), 0);
  const input = "rounded border px-2 py-2";

  return (
    <div className="space-y-5">
      {active && <><AutoRefresh seconds={20} /><NotificationPermission compact /></>}
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{tr("Espace coursier", "Courier space")}</h1><Link href="/colis/reclamations" className="text-sm font-semibold underline">{tr("Réclamations", "Claims")}</Link><Link href="/colis" className="text-sm font-semibold underline">{tr("Colis", "Parcels")}</Link></div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.ref && <CodeFromQr parcel={searchParams.ref.toUpperCase()} />}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {job && (
        <section className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p className="text-base font-bold">{tr("Coursier salarié :", "Employed courier:")} {job.company}</p>
          <p>{job.city} · {job.plate}{job.active ? "" : ` · ${tr("en congé", "on leave")}`}{job.phone && <> · <a href={`tel:${job.phone}`} className="font-semibold underline">{tr("Appeler la compagnie", "Call the company")}</a></>}</p>
          {job.problem ? <p className="font-semibold text-red-700">{tx(job.problem)}. {tr("Votre compagnie ne peut pas vous donner de tournée.", "Your company cannot give you a round.")}</p> : <p className="text-navy/70">{tr("Votre compagnie prépare vos tournées et vous paie. Les colis à faire sont affichés ici, dans l'ordre.", "Your company prepares your rounds and pays you. The parcels to handle are shown here, in order.")}</p>}
        </section>
      )}
      {!active && <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Le rôle « Coursier » n'est pas actif (", "The “Courier” role is not active (")}{role ? tx(ROLE_STATUS[role.status]) : tr("non demandé", "not requested")}{tr("). Demandez-le depuis", "). Request it from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link> {tr("avec votre permis, la carte grise et l'assurance.", "with your licence, vehicle registration and insurance.")}</p>}

      {active && me && (
        <form action={courierOnline} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
          <span className={me.online ? "font-bold text-green-700" : "font-bold"}>{me.online ? tr("● En ligne", "● Online") : tr("Hors ligne", "Offline")} — {me.zone}, {me.city} · {me.plate}</span>
          <button name="online" value={me.online ? "non" : "oui"} className={me.online ? "rounded border px-3 py-1 font-bold" : "rounded bg-green-700 px-4 py-2 font-bold text-white"}>{me.online ? tr("Passer hors ligne", "Go offline") : tr("Passer en ligne", "Go online")}</button>
        </form>
      )}

      {mine.length > 0 && (
        <section className="space-y-3">
          <h2 className="font-bold">{tr("Mes missions (", "My jobs (")}{mine.length}) · {load.toLocaleString("fr-FR")} kg · {held.length} {tr("colis en main", "parcel in hand")}</h2>
          {mine.map((m, i) => {
            const salaried = m.round_day !== null && !m.to_return;
            const maps = `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(`${m.address}, ${m.zone}, ${m.trip.split(" → ")[m.kind === "collecte" ? 0 : 1]}, Côte d'Ivoire`)}`;
            const station = `${tr("gare", "station")} ${m.company}${m.station ? `, ${m.station}` : ""}`;
            return (
              <Fragment key={m.id}>
              {salaried && (i === 0 || mine[i - 1].round_day !== m.round_day) && <h3 className="font-bold">{tr("Tournée du", "Round of")} {fmtDay(m.round_day!)}</h3>}
              <div className={`space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm ${m.ref === searchParams.ref ? "border-2 border-amber" : ""}`}>
                <p className="text-base font-bold">{m.to_return ? tr("À rendre à l'expéditeur", "To return to the sender") : m.kind === "collecte" ? tr("Collecte", "Collection") : tr("Livraison", "Delivery")} · {m.ref} <span className="text-sm font-normal">· {m.weight_kg} kg · {tx(COLIS_SERVICE_LABELS[m.service])} · {m.to_return ? tr("non payée", "unpaid") : salaried ? tr("tournée", "round") : fcfa(m.net_fcfa)}</span></p>
                <p><b>{m.mode === "relais" ? tr("Point relais", "Pick-up point") : m.contact_name}</b> · {m.zone}, {m.address}{m.landmark ? ` · ${m.landmark}` : ""}</p>
                <p className="flex flex-wrap gap-3"><a href={`tel:${m.contact_phone}`} className="font-semibold underline">{tr("Appeler", "Call")} {m.contact_phone}</a><a href={maps} target="_blank" rel="noreferrer" className="font-semibold underline">{tr("Voir sur la carte", "See on the map")}</a></p>
                {(() => { const at = points.find((x) => x.object_id === m.id); return at && !m.to_return ? <SpotView title={tr("Lieu exact :", "Exact place:")} spot={{ side: "depart", note: [at.note, m.landmark].filter(Boolean).join(" · "), lat: at.lat ?? undefined, lon: at.lon ?? undefined }} /> : null; })()}
                {m.mode === "domicile" && !m.to_return && ((m.kind === "collecte" && m.status === "prise") || (m.kind === "livraison" && m.status === "recupere")) && <DriverLive key={m.id} kind="colis" ride={m.id} />}
                {m.slot_at && <p>{tr("Créneau :", "Time slot:")} <b>{fmtSlot(m.slot_at)}</b></p>}
                {!m.to_return && !(m.kind === "livraison" && m.status === "recupere") && <p>{m.status === "retour" ? `${tr("À rapporter :", "To bring back:")} ${station}` : m.kind === "collecte" ? `${tr("À déposer :", "To drop off:")} ${station}${tr(", avant", ", before")} ${fmtDate(new Date(Date.parse(m.departs_at) - 3600000).toISOString())}` : `${tr("À prendre :", "To pick up:")} ${station}`} ({m.trip})</p>}

                {m.to_return ? (
                  <form action={giveBack} className="flex flex-wrap gap-2"><input type="hidden" name="from" value="coursier" /><input type="hidden" name="ref" value={m.ref} /><input name="otp" required inputMode="numeric" maxLength={6} aria-label={tr("Code de l'expéditeur", "Sender's code")} placeholder={tr("Code de l'expéditeur", "Sender's code")} className={input} /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Colis rendu", "Parcel returned")}</button></form>
                ) : m.status === "prise" ? (
                  <>
                    {m.kind === "collecte" && m.mode === "domicile" && (
                      <form action={pickParcel} className="flex flex-wrap gap-2"><input type="hidden" name="leg" value={m.id} />
                        <input name="weight" required inputMode="decimal" aria-label={tr("Poids pesé en kg", "Weight in kg")} placeholder={tr("Poids pesé (kg)", "Weight (kg)")} className={`${input} w-36`} /><input name="code" required inputMode="numeric" maxLength={4} aria-label={tr("Code de collecte", "Collection code")} placeholder={tr("Code de collecte", "Collection code")} className={`${input} w-36`} />
                        <button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("J'ai le colis", "I have the parcel")}</button>
                      </form>
                    )}
                    {m.kind === "collecte" && m.mode === "relais" && <p>{tr("Présentez-vous au point relais : il confirme la remise du colis", "Go to the pick-up point: they confirm handing over the parcel")} {m.ref}.</p>}
                    {m.kind === "livraison" && <p>{tr("Présentez-vous à la gare : l'agent confirme la remise du colis", "Go to the station: the agent confirms handing over the parcel")} {m.ref}.</p>}
                    {salaried ? <p className="text-navy/70">{tr("Un empêchement ? Appelez votre compagnie : elle seule change la tournée.", "Something in the way? Call your company: only they can change the round.")}</p> : <form action={untakeMission}><input type="hidden" name="leg" value={m.id} /><button className="font-semibold underline" type="submit">{tr("Renoncer à cette mission", "Give up this job")}</button></form>}
                  </>
                ) : m.kind === "collecte" ? <p className="font-semibold">{salaried ? tr("Colis en main. À la gare, l'agent le pèse et le reçoit.", "Parcel in hand. At the station, the agent weighs it and takes it.") : tr("Colis en main. À la gare, l'agent le pèse et vous êtes payé.", "Parcel in hand. At the station, the agent weighs it and you are paid.")}</p>
                  : m.mode === "relais" ? <p className="font-semibold">{salaried ? tr("Colis en main. Au point relais, la personne confirme la réception.", "Parcel in hand. At the pick-up point, the person confirms receiving it.") : tr("Colis en main. Au point relais, la personne confirme la réception et vous êtes payé.", "Parcel in hand. At the pick-up point, the person confirms receiving it and you are paid.")}</p>
                  : (
                  <>
                    <form action={deliverHome} className="flex flex-wrap gap-2">{salaried && <input type="hidden" name="salaried" value="1" />}<input type="hidden" name="ref" value={m.ref} /><input type="hidden" name="leg" value={m.id} /><input name="otp" required inputMode="numeric" maxLength={6} aria-label={tr("Code du destinataire", "Recipient's code")} placeholder={tr("Code du destinataire", "Recipient's code")} className={input} /><SignaturePad signer={m.contact_name} /><button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">{tr("Colis livré", "Parcel delivered")}</button></form>
                    {m.last_failure && <p className="font-semibold text-red-700">{tr("Passage", "Attempt")} {m.attempts} : {m.last_failure}</p>}
                    {m.status === "retour" ? <p className="font-semibold">{salaried ? tr("Rapportez ce colis à la gare : l'agent confirme.", "Bring this parcel back to the station: the agent confirms.") : tr("Rapportez ce colis à la gare : l'agent confirme et vous êtes payé.", "Bring this parcel back to the station: the agent confirms and you are paid.")}</p> : (
                      <form action={failDelivery} className="flex flex-wrap gap-2">{salaried && <input type="hidden" name="salaried" value="1" />}<input type="hidden" name="leg" value={m.id} /><select name="reason" aria-label={tr("Motif", "Reason")} className={input}>{Object.entries(LEG_FAILURES).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select><button className="rounded border border-red-600 px-3 py-2 font-bold text-red-700" type="submit">{tr("Livraison impossible", "Delivery not possible")}</button></form>
                    )}
                  </>
                )}
                <ColisPhotos parcelId={m.parcel_id} photos={photos.get(m.id) ?? []} />
              </div>
              </Fragment>
            );
          })}
        </section>
      )}

      {active && me && (
        <section className="space-y-2">
          <h2 className="font-bold">{tr("Missions à prendre à", "Jobs available in")} {me.city} ({(open ?? []).length})</h2>
          {(open ?? []).length === 0 && <p className="text-sm text-navy/70">{tr("Aucune mission pour le moment. La liste se met à jour toute seule.", "No job for now. The list updates by itself.")}</p>}
          {((open ?? []) as Mission[]).map((m) => (
            <form key={m.id} action={takeMission} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
              <input type="hidden" name="leg" value={m.id} />
              <div>
                <p className="font-bold">{m.kind === "collecte" ? `${tr("Collecte :", "Collection:")} ${m.zone} ${tr("→ gare", "→ station")}` : `${tr("Livraison : gare →", "Delivery: station →")} ${m.zone}`}{m.near ? tr(" · votre quartier", " · your area") : ""}</p>
                <p>{m.mode === "relais" ? tr("Point relais", "Pick-up point") : tr("À domicile", "To the door")} · {m.weight_kg} kg{m.fragile ? " · fragile" : ""} · {m.slot_at ? fmtSlot(m.slot_at) : m.kind === "collecte" ? `${tr("avant", "before")} ${fmtDate(new Date(Date.parse(m.departs_at) - 3600000).toISOString())}` : tr("dès que possible", "as soon as possible")}</p>
                <p>{tr("Vous gagnez", "You earn")} <b>{fcfa(m.net_fcfa)}</b></p>
              </div>
              <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Accepter", "Accept")}</button>
            </form>
          ))}
        </section>
      )}

      {active && (
        <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">{me ? tr("Mes gains", "My earnings") : tr("Mes missions terminées", "My completed jobs")}</h2>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">{((stats ?? []) as Stat[]).map((s) => <div key={s.period} className="rounded bg-sand p-2"><p className="text-xs">{tx(s.period)}</p>{(me || !job) && <p className="font-extrabold">{fcfa(s.net_fcfa)}</p>}<p className="text-xs">{s.missions} {tr("mission(s)", "job(s)")}{s.failed > 0 ? `, ${s.failed} ${tr("non livrée(s)", "not delivered")}` : ""}</p></div>)}</div>
          <details open={!me && !job}><summary className="cursor-pointer font-semibold">{job && !me ? tr("Travailler aussi comme coursier indépendant", "Also work as an independent courier") : me ? tr("Modifier ma ville ou mon véhicule", "Change my city or my vehicle") : tr("Ma ville et mon véhicule", "My city and my vehicle")}</summary>
            <form action={saveCourier} className="mt-2 grid gap-2 sm:grid-cols-2">
              <label>{tr("Ville", "City")}<select name="city" defaultValue={me?.city ?? "Abidjan"} className={`${input} mt-1 block w-full`}><CityOptions places={places} /></select></label>
              <label>{tr("Quartier à Abidjan", "Area in Abidjan")}<select name="zone" defaultValue={me?.zone} className={`${input} mt-1 block w-full`}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label>
              <label>{tr("Quartier dans une autre ville", "Area in another city")}<input name="zone_other" maxLength={60} defaultValue={me && me.city !== "Abidjan" ? me.zone : ""} className={`${input} mt-1 block w-full`} /></label>
              <label>{tr("Véhicule", "Vehicle")}<select name="vehicle" defaultValue={me?.vehicle ?? "moto"} className={`${input} mt-1 block w-full`}>{Object.entries(VEHICLES).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select></label>
              <label>{tr("Plaque", "Number plate")}<input name="plate" required minLength={3} maxLength={20} defaultValue={me?.plate} className={`${input} mt-1 block w-full`} /></label>
              <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
            </form>
          </details>
          {(me || !job) && <p className="text-xs text-navy/70">{tr("Vous recevez le prix payé par le client moins 12 % pour Transvia, et moins 200 FCFA quand un point relais intervient. Une livraison impossible après deux passages est payée au retour en gare.", "You receive the price paid by the customer minus 12% for Transvia, and minus 200 FCFA when a pick-up point is involved. A delivery that fails after two attempts is paid when the parcel is back at the station.")}</p>}
        </section>
      )}
    </div>
  );
}
