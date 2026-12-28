import RideLive from "@/components/RideLive";
import SpotPick from "@/components/SpotPick";
import type { Place } from "@/lib/carte";
import { getTr } from "@/lib/langue";
import Link from "next/link";
import Signature, { type Signed } from "@/components/Signature";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import { HomeFields } from "@/components/PlaceFields";
import { siteOrigin } from "@/lib/bus";
import { arrivalOf, CLAIM_FAULTS, CLAIM_PARTIES, LEG_STATUS, parcelText, shift, type Leg } from "@/lib/colis";
import { smsLink, waLink } from "@/lib/phone";
import { COLIS_CLAIM_LABELS, COLIS_CLAIM_STATUS, COLIS_PLACE_LABELS, COLIS_SERVICE_LABELS, COLIS_STATUS_LABELS } from "@/lib/roles";
import { cancelParcel, changeLeg, legToStation, openClaim, saveLegPoint } from "./actions";
import CityOptions from "@/components/CityOptions";
import { getPlaces } from "@/lib/pays";

export const dynamic = "force-dynamic";

type Dep = { id: string; company_name: string; origin: string; destination: string; departs_at: string; delay_min: number; kg_left: number };
type Trip = { origin: string; destination: string; departs_at: string; arrives_at: string; delay_min: number };

export default async function ColisPage({ searchParams }: { searchParams: { from?: string; to?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fmtSlot, fcfa } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: deps }, { data: parcels }] = await Promise.all([
    supabase.rpc("colis_departures", { p_origin: searchParams.from || null, p_destination: searchParams.to || null }),
    supabase.from("colis_parcels")
      .select("id, group_id, ref, status, place, pickup_mode, delivery_mode, arrival_state, recipient_name, recipient_phone, weight_kg, service, total_fcfa, refunded_fcfa, declared_value_fcfa, created_at, bus_departures(origin, destination, departs_at, arrives_at, delay_min)")
      .eq("sender_id", user!.id).order("created_at", { ascending: false }).limit(30),
  ]);
  const list = parcels ?? [];
  const toReturn = (p: { status: string; place: string }) => p.status === "annule" && !["expediteur", "autocar"].includes(p.place);
  const live = list.filter((p) => !["livre", "annule"].includes(p.status) || toReturn(p));
  const details = new Map(await Promise.all(live.map(async (p) => {
    const [otp, code, legs, photos] = await Promise.all([
      supabase.rpc("colis_my_otp", { p_parcel: p.id }), supabase.rpc("colis_my_pickup_code", { p_parcel: p.id }), supabase.rpc("colis_parcel_legs", { p_parcel: p.id }), supabase.rpc("colis_photo_list", { p_parcel: p.id }),
    ]);
    return [p.id as string, { otp: otp.data as string | null, code: code.data as string | null, legs: (legs.data ?? []) as Leg[], photos: (photos.data ?? []) as Photo[] }] as const;
  })));
  const legIds = [...details.values()].flatMap((x) => x.legs.filter((l) => l.mode === "domicile").map((l) => l.id));
  const points = legIds.length ? ((await supabase.rpc("points_get", { p_legs: legIds, p_trips: [] })).data ?? []) as Place[] : [];
  const homes = live.filter((p) => p.delivery_mode === "domicile").map((p) => p.id);
  const links = new Map((((homes.length ? (await supabase.rpc("point_links", { p_parcels: homes })).data : null) ?? []) as { parcel_id: string; token: string }[]).map((l) => [l.parcel_id, l.token]));
  const { data: signedRows } = await supabase.rpc("colis_signature_list", { p_parcels: list.filter((p) => p.status === "livre").map((p) => p.id) });
  const signed = new Map(((signedRows ?? []) as Signed[]).map((x) => [x.parcel_id, x]));
  const { data: claims } = await supabase.from("colis_claims").select("id, parcel_id, kind, status, indemnity_fcfa, decision_note, fault").eq("claimant_id", user!.id).order("created_at");
  const { data: partyRows } = await supabase.rpc("colis_claim_parties", { p_claims: (claims ?? []).map((k) => k.id) });
  const versions = (id: string) => ((partyRows ?? []) as { claim_id: string; party: string; name: string | null; body: string | null }[]).filter((x) => x.claim_id === id);
  const inGroup = (g: string | null) => (g ? list.filter((p) => p.group_id === g).length : 0);
  const origin = siteOrigin();

  return (
    <div className="space-y-5">
      {live.length > 0 && <AutoRefresh seconds={20} />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Colis", "Parcels")}</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold">
          <Link href="/suivi" className="underline">{tr("Suivre un colis", "Track a parcel")}</Link>
          <Link href="/colis/coursier" className="underline">{tr("Espace coursier", "Courier area")}</Link>
          <Link href="/colis/relais" className="underline">{tr("Point relais", "Pick-up point")}</Link>
          <Link href="/colis/gare" className="underline">{tr("Espace gare", "Station area")}</Link>
        </div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}

      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Envoyer un colis (30 kg maximum)", "Send a parcel (30 kg maximum)")}</h2>
        <p className="text-sm text-navy/70">{tr("Votre colis voyage dans l'autocar du départ choisi. Déposez-le en gare ou dans un point relais, ou faites venir un coursier. Au-delà de 30 kg, utilisez Transvia Fret.", "Your parcel travels on the coach you choose. Drop it at the station or a pick-up point, or have a courier collect it. Above 30 kg, use Transvia Freight.")}</p>
        <form className="flex flex-wrap gap-2">
          <select name="from" aria-label={tr("Ville de départ", "Departure city")} defaultValue={searchParams.from ?? ""} className="rounded border px-2 py-2"><option value="">{tr("Départ (toutes)", "From (any city)")}</option><CityOptions places={places} /></select>
          <select name="to" aria-label={tr("Ville d'arrivée", "Arrival city")} defaultValue={searchParams.to ?? ""} className="rounded border px-2 py-2"><option value="">{tr("Arrivée (toutes)", "To (any city)")}</option><CityOptions places={places} /></select>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Rechercher", "Search")}</button>
        </form>
        {((deps ?? []) as Dep[]).length === 0 && <p className="text-sm text-navy/70">{tr("Aucun départ ouvert aux colis pour le moment (le dépôt ferme 1 h avant le départ).", "No departure open to parcels for now (drop-off closes 1 h before departure).")}</p>}
        {((deps ?? []) as Dep[]).map((d) => (
          <div key={d.id} className="flex flex-wrap items-center justify-between gap-2 rounded border px-3 py-2 text-sm">
            <span><b>{d.origin} → {d.destination}</b> · {d.company_name} · {fmtDate(d.departs_at)}{d.delay_min > 0 ? ` ${tr("(retard +", "(delay +")}${d.delay_min} min)` : ""}</span>
            <Link href={`/colis/envoyer/${d.id}`} className="rounded bg-amber px-3 py-1 font-bold text-navy">{tr("Envoyer", "Send")}</Link>
          </div>
        ))}
      </section>

      <section className="space-y-3">
        <h2 className="font-bold">{tr("Mes colis", "My parcels")}</h2>
        {list.length === 0 && <p className="text-sm text-navy/70">{tr("Aucun colis.", "No parcel.")}</p>}
        {list.map((p) => {
          const mine = (claims ?? []).filter((k) => k.parcel_id === p.id);
          // Un colis remis peut être abîmé ou ouvert ; un colis en route peut être en retard ou perdu.
          const kinds = (p.status === "livre" ? ["endommage", "altere"] : ["enregistre", "annule"].includes(p.status) ? [] : ["retard", "perdu"]).filter((k) => !mine.some((m) => m.kind === k));
          const d = (Array.isArray(p.bus_departures) ? p.bus_departures[0] : p.bus_departures) as Trip | null;
          const x = details.get(p.id);
          const back = toReturn(p);
          const where = p.delivery_mode === "domicile" ? tr("Un coursier vous le livrera.", "A courier will deliver it to you.") : p.delivery_mode === "relais" ? tr("Il sera à retirer dans un point relais.", "You will collect it from a pick-up point.") : `${tr("Il sera à retirer à la gare de", "You will collect it at the station of")} ${d?.destination}.`;
          const text = x?.otp ? parcelText(p, x.otp, origin, where, links.get(p.id)) : "";
          return (
            <div key={p.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <p className="font-bold">{d?.origin} → {d?.destination} <span className="text-sm font-normal">{tr("· pour", "· for")} {p.recipient_name}{inGroup(p.group_id) > 1 ? ` ${tr("· envoi de", "· shipment of")} ${inGroup(p.group_id)} ${tr("colis, même code", "parcels, same code")}` : ""}</span></p>
                <Link href={`/suivi?ref=${p.ref}`} className="rounded bg-navy px-2 py-1 text-xs font-bold text-white">{p.ref}</Link>
              </div>
              <p className="text-sm text-navy/70">{d ? fmtDate(d.departs_at) : ""} · {p.weight_kg} kg · {tx(COLIS_SERVICE_LABELS[p.service])} · {fcfa(p.total_fcfa)} {tr("· valeur déclarée", "· declared value")} {fcfa(p.declared_value_fcfa)}</p>
              <p className="text-sm font-bold">{tx(COLIS_STATUS_LABELS[p.status])}{x ? `, ${tx(COLIS_PLACE_LABELS[p.place])}` : ""}{p.arrival_state === "abime" ? tr(" · signalé abîmé", " · reported damaged") : p.arrival_state === "manquant" ? tr(" · recherche en cours", " · being searched for") : ""}{p.refunded_fcfa > 0 && p.status !== "annule" ? ` · ${fcfa(p.refunded_fcfa)} ${tr("rendus", "returned")}` : p.refunded_fcfa > 0 ? ` : ${fcfa(p.refunded_fcfa)}` : ""}</p>

              {x?.code && <p className="rounded bg-amber/20 p-2 text-sm">{tr("Code de collecte, à donner au coursier quand il prend le colis :", "Collection code, to give the courier when they take the parcel:")} <b className="text-lg tracking-widest">{x.code}</b></p>}
              {x?.otp && !back && (
                <div className="space-y-2 rounded bg-amber/20 p-2 text-sm">
                  <p>{tr("Code de retrait pour", "Collection code for")} {p.recipient_name} : <b className="text-lg tracking-widest">{x.otp}</b>{tr(". Seul le destinataire le donne, au moment où il reçoit le colis.", ". Only the recipient gives it, when they receive the parcel.")}</p>
                  <p className="flex flex-wrap items-center gap-2">{tr("L'envoyer au destinataire :", "Send it to the recipient:")} <a href={waLink(p.recipient_phone, text)} target="_blank" rel="noreferrer" className="rounded bg-green-700 px-3 py-1 font-bold text-white">WhatsApp</a><a href={smsLink(p.recipient_phone, text)} className="rounded bg-navy px-3 py-1 font-bold text-white">SMS</a><a href={`/retrait#${p.ref}.${x.otp}`} target="_blank" rel="noreferrer" className="font-semibold underline">{tr("Voir son QR code", "See their QR code")}</a></p>
                </div>
              )}
              {back && <p className="rounded bg-amber/20 p-2 text-sm">{tr("Votre colis est", "Your parcel is")} {tx(COLIS_PLACE_LABELS[p.place])}{tr(". Récupérez-le en donnant le code", ". Get it back by giving the code")} <b className="text-lg tracking-widest">{x?.otp}</b> {tr("au moment où on vous le rend.", "when it is handed to you.")}</p>}

              {x?.legs.filter((l) => l.status !== "annulee").map((l) => (
                <div key={l.id} className="space-y-1 rounded border p-2 text-sm">
                  <p><b>{l.kind === "collecte" ? tr("Collecte", "Collection") : tr("Livraison", "Delivery")}</b> ({l.mode === "relais" ? tr("point relais", "pick-up point") : tr("à domicile", "at home")}, {fcfa(l.fee_fcfa)}) : {tx(LEG_STATUS[l.status])}</p>
                  <p>{l.zone}, {l.address}{l.slot_at ? ` · ${fmtSlot(l.slot_at)}` : ""}{l.mode === "relais" && l.landmark ? ` · ${l.landmark}` : ""}</p>
                  {l.courier_name && <p>{tr("Coursier :", "Courier:")} <b>{l.courier_name}</b>{l.courier_phone ? <> · <a href={`tel:${l.courier_phone}`} className="underline">{l.courier_phone}</a></> : ""}</p>}
                  {l.mode === "domicile" && ((l.kind === "collecte" && l.status === "prise") || (l.kind === "livraison" && l.status === "recupere")) && (() => { const g = points.find((q) => q.object_id === l.id); return <RideLive kind="colis" ride={l.id} stage="approche" goal={g?.lat != null && g.lon != null ? { lat: g.lat, lon: g.lon } : null} />; })()}
                  {l.last_failure && <p className="font-semibold text-red-700">{tr("Dernier passage sans succès :", "Last unsuccessful visit:")} {l.last_failure}</p>}
                  {l.kind === "livraison" && links.has(p.id) && <p>{tr("Le message au destinataire contient un lien pour montrer sa porte sur la carte, sans compte.", "The message to the recipient includes a link to show their door on the map, with no account.")} <a href={`/lieu/${links.get(p.id)}`} target="_blank" rel="noreferrer" className="font-semibold underline">{tr("Voir ce lien", "See this link")}</a></p>}
                  {l.mode === "domicile" && d && (["attente", "disponible", "prise"].includes(l.status) || (l.kind === "livraison" && l.status === "recupere")) && (() => { const at = points.find((x) => x.object_id === l.id); return (
                    <details className="rounded bg-sand p-2"><summary className="cursor-pointer font-semibold">{at ? tr("Lieu exact indiqué ✓ : voir ou changer", "Exact place given ✓: see or change") : tr("Indiquer le lieu exact au coursier", "Give the courier the exact place")}</summary>
                      <form action={saveLegPoint} className="mt-2 space-y-2 rounded bg-white p-2"><input type="hidden" name="leg" value={l.id} />
                        <SpotPick key={`${l.id}${at?.lat}`} side="depart" zone={l.zone} city={l.kind === "collecte" ? d.origin : d.destination} mine={l.kind === "collecte"} spot={at?.lat != null && at.lon != null ? { lat: at.lat, lon: at.lon } : null} title={`${l.zone}, ${l.address}`} />
                        {at?.by_recipient && <p className="font-semibold text-green-700">{tr("Indiqué par le destinataire", "Given by the recipient")}{at.note ? ` : ${at.note}` : ""}</p>}
                        <p className="text-xs text-navy/70">{tr("Seul le coursier qui a la mission voit ce lieu. Il est effacé à la fin.", "Only the courier who has the job sees this place. It is deleted at the end.")}</p>
                        <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Enregistrer le lieu", "Save the place")}</button>
                      </form></details>); })()}
                  {["attente", "disponible"].includes(l.status) && !(l.kind === "collecte" && p.place !== "expediteur") && (
                    <div className="flex flex-wrap items-start gap-3">
                      {l.mode === "domicile" && d && (
                        <details className="w-full"><summary className="cursor-pointer font-semibold underline">{tr("Modifier l'adresse ou le créneau", "Change the address or time slot")}</summary>
                          <form action={changeLeg} className="mt-2 space-y-2"><input type="hidden" name="leg" value={l.id} />
                            <HomeFields prefix="pick" city={l.kind === "collecte" ? d.origin : d.destination} min={l.kind === "collecte" ? shift(null) : arrivalOf(d)} max={l.kind === "collecte" ? shift(d.departs_at, -4) : shift(arrivalOf(d), 168)} contact={tr("Inchangé", "Unchanged")}
                              values={{ zone: l.zone, address: l.address, landmark: l.landmark, name: l.contact_name, phone: l.contact_phone, date: l.slot_at?.slice(0, 10), hour: l.slot_at ? new Date(l.slot_at).getUTCHours() : undefined }} />
                            <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
                          </form>
                        </details>
                      )}
                      <form action={legToStation}><input type="hidden" name="leg" value={l.id} /><button className="font-semibold underline" type="submit">{l.kind === "collecte" ? tr("Je dépose moi-même en gare", "I will drop it at the station myself") : tr("Retrait en gare à la place", "Collect at the station instead")} ({fcfa(l.fee_fcfa)} {tr("rendus)", "returned)")}</button></form>
                    </div>
                  )}
                </div>
              ))}

              {signed.has(p.id) && <Signature s={signed.get(p.id)!} />}
              {x && <ColisPhotos parcelId={p.id} photos={x.photos} />}
              <div className="flex flex-wrap items-center gap-3 text-sm">
                {p.status === "enregistre" && <Link href={`/colis/etiquette/${p.id}`} className="font-semibold underline">{tr("Étiquette à coller", "Label to stick on")}</Link>}
                {p.status === "enregistre" && p.place === "expediteur" && (
                  <form action={cancelParcel}><input type="hidden" name="parcel" value={p.id} />
                    <button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">{tr("Annuler", "Cancel")} {(() => { const c = x?.legs.find((l) => l.kind === "collecte" && l.status === "prise"); return c ? `${tr("(frais de", "(fee of")} ${fcfa(Math.floor(c.fee_fcfa / 2))} ${tr("pour le coursier)", "for the courier)")}` : tr("(remboursement intégral)", "(full refund)"); })()}</button></form>
                )}
              </div>
              {mine.map((k) => <p key={k.id} className="rounded bg-sand p-2 text-sm"><b>{tx(COLIS_CLAIM_LABELS[k.kind])}</b> · <b>{tx(COLIS_CLAIM_STATUS[k.status])}</b>{k.indemnity_fcfa > 0 ? ` · ${fcfa(k.indemnity_fcfa)}` : ""}{k.decision_note ? <><br />{k.decision_note}</> : ""}{k.fault ? <><br />{tr("Responsable :", "Responsible:")} <b>{tx(CLAIM_FAULTS[k.fault])}</b></> : ""}{versions(k.id).map((v) => <span key={v.party + v.name} className="mt-1 block border-t pt-1">{tx(CLAIM_PARTIES[v.party])}{v.name ? ` ${v.name}` : ""} : {v.body ?? tr("pas encore de réponse", "no reply yet")}</span>)}</p>)}
              {kinds.length > 0 && (
                <details className="text-sm">
                  <summary className="cursor-pointer font-semibold underline">{tr("Signaler un problème", "Report a problem")}</summary>
                  <form action={openClaim} className="mt-2 flex flex-wrap gap-2">
                    <input type="hidden" name="parcel" value={p.id} />
                    <select name="kind" aria-label={tr("Type de problème", "Type of problem")} className="rounded border px-2 py-1">{kinds.map((k) => <option key={k} value={k}>{tx(COLIS_CLAIM_LABELS[k])}</option>)}</select>
                    <input name="description" required minLength={5} aria-label={tr("Description", "Description")} placeholder={tr("Décrivez le problème", "Describe the problem")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" />
                    <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Envoyer", "Send")}</button>
                    <span className="w-full text-xs text-navy/70">{tr("La compagnie, le coursier et le point relais qui ont eu le colis lisent votre description et peuvent répondre. Votre nom n'est pas affiché.", "The company, courier and pick-up point that handled the parcel read your description and can reply. Your name is not shown.")}</span>
                  </form>
                </details>
              )}
            </div>
          );
        })}
      </section>
    </div>
  );
}
