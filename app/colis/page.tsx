import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import AutoRefresh from "@/components/AutoRefresh";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import { HomeFields } from "@/components/PlaceFields";
import { siteOrigin } from "@/lib/bus";
import { LEG_STATUS, fmtSlot, parcelText, type Leg } from "@/lib/colis";
import { smsLink, waLink } from "@/lib/phone";
import { CITIES, COLIS_CLAIM_LABELS, COLIS_PLACE_LABELS, COLIS_SERVICE_LABELS, COLIS_STATUS_LABELS, dayPlus, fcfa, fmtDate } from "@/lib/roles";
import { cancelParcel, changeLeg, legToStation, openClaim } from "./actions";

export const dynamic = "force-dynamic";

type Dep = { id: string; company_name: string; origin: string; destination: string; departs_at: string; delay_min: number; kg_left: number };
type Trip = { origin: string; destination: string; departs_at: string; arrives_at: string };
const day = (iso: string, plus = 0) => new Date(Date.parse(iso) + plus * 86400000).toISOString().slice(0, 10);

export default async function ColisPage({ searchParams }: { searchParams: { from?: string; to?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: deps }, { data: parcels }] = await Promise.all([
    supabase.rpc("colis_departures", { p_origin: searchParams.from || null, p_destination: searchParams.to || null }),
    supabase.from("colis_parcels")
      .select("id, ref, status, place, pickup_mode, delivery_mode, arrival_state, recipient_name, recipient_phone, weight_kg, service, total_fcfa, refunded_fcfa, declared_value_fcfa, created_at, bus_departures(origin, destination, departs_at, arrives_at)")
      .eq("sender_id", user!.id).order("created_at", { ascending: false }).limit(20),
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
  const origin = siteOrigin();

  return (
    <div className="space-y-5">
      {live.length > 0 && <AutoRefresh seconds={20} />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">Colis</h1>
        <div className="flex flex-wrap gap-3 text-sm font-semibold">
          <Link href="/suivi" className="underline">Suivre un colis</Link>
          <Link href="/colis/coursier" className="underline">Espace coursier</Link>
          <Link href="/colis/relais" className="underline">Point relais</Link>
          <Link href="/colis/gare" className="underline">Espace gare</Link>
        </div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}

      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">Envoyer un colis (30 kg maximum)</h2>
        <p className="text-sm text-navy/70">Votre colis voyage dans l&apos;autocar du départ choisi. Déposez-le en gare ou dans un point relais, ou faites venir un coursier. Au-delà de 30 kg, utilisez Transvia Fret.</p>
        <form className="flex flex-wrap gap-2">
          <select name="from" aria-label="Ville de départ" defaultValue={searchParams.from ?? ""} className="rounded border px-2 py-2"><option value="">Départ (toutes)</option>{CITIES.map((c) => <option key={c}>{c}</option>)}</select>
          <select name="to" aria-label="Ville d'arrivée" defaultValue={searchParams.to ?? ""} className="rounded border px-2 py-2"><option value="">Arrivée (toutes)</option>{CITIES.map((c) => <option key={c}>{c}</option>)}</select>
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Rechercher</button>
        </form>
        {((deps ?? []) as Dep[]).length === 0 && <p className="text-sm text-navy/60">Aucun départ ouvert aux colis pour le moment (le dépôt ferme 1 h avant le départ).</p>}
        {((deps ?? []) as Dep[]).map((d) => (
          <div key={d.id} className="flex flex-wrap items-center justify-between gap-2 rounded border px-3 py-2 text-sm">
            <span><b>{d.origin} → {d.destination}</b> · {d.company_name} · {fmtDate(d.departs_at)}{d.delay_min > 0 ? ` (retard +${d.delay_min} min)` : ""}</span>
            <Link href={`/colis/envoyer/${d.id}`} className="rounded bg-amber px-3 py-1 font-bold text-navy">Envoyer</Link>
          </div>
        ))}
      </section>

      <section className="space-y-3">
        <h2 className="font-bold">Mes colis</h2>
        {list.length === 0 && <p className="text-sm text-navy/60">Aucun colis.</p>}
        {list.map((p) => {
          const d = (Array.isArray(p.bus_departures) ? p.bus_departures[0] : p.bus_departures) as Trip | null;
          const x = details.get(p.id);
          const back = toReturn(p);
          const where = p.delivery_mode === "domicile" ? "Un coursier vous le livrera." : p.delivery_mode === "relais" ? "Il sera à retirer dans un point relais." : `Il sera à retirer à la gare de ${d?.destination}.`;
          const text = x?.otp ? parcelText(p, x.otp, origin, where) : "";
          return (
            <div key={p.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <p className="font-bold">{d?.origin} → {d?.destination} <span className="text-sm font-normal">· pour {p.recipient_name}</span></p>
                <Link href={`/suivi?ref=${p.ref}`} className="rounded bg-navy px-2 py-1 text-xs font-bold text-white">{p.ref}</Link>
              </div>
              <p className="text-sm text-navy/70">{d ? fmtDate(d.departs_at) : ""} · {p.weight_kg} kg · {COLIS_SERVICE_LABELS[p.service]} · {fcfa(p.total_fcfa)} · valeur déclarée {fcfa(p.declared_value_fcfa)}</p>
              <p className="text-sm font-bold">{COLIS_STATUS_LABELS[p.status]}{x ? `, ${COLIS_PLACE_LABELS[p.place]}` : ""}{p.arrival_state === "abime" ? " · signalé abîmé" : p.arrival_state === "manquant" ? " · recherche en cours" : ""}{p.refunded_fcfa > 0 && p.status !== "annule" ? ` · ${fcfa(p.refunded_fcfa)} rendus` : p.refunded_fcfa > 0 ? ` : ${fcfa(p.refunded_fcfa)}` : ""}</p>

              {x?.code && <p className="rounded bg-amber/20 p-2 text-sm">Code de collecte, à donner au coursier quand il prend le colis : <b className="text-lg tracking-widest">{x.code}</b></p>}
              {x?.otp && !back && (
                <div className="space-y-2 rounded bg-amber/20 p-2 text-sm">
                  <p>Code de retrait pour {p.recipient_name} : <b className="text-lg tracking-widest">{x.otp}</b>. Seul le destinataire le donne, au moment où il reçoit le colis.</p>
                  <p className="flex flex-wrap items-center gap-2">L&apos;envoyer au destinataire : <a href={waLink(p.recipient_phone, text)} target="_blank" rel="noreferrer" className="rounded bg-green-600 px-3 py-1 font-bold text-white">WhatsApp</a><a href={smsLink(p.recipient_phone, text)} className="rounded bg-navy px-3 py-1 font-bold text-white">SMS</a></p>
                </div>
              )}
              {back && <p className="rounded bg-amber/20 p-2 text-sm">Votre colis est {COLIS_PLACE_LABELS[p.place]}. Récupérez-le en donnant le code <b className="text-lg tracking-widest">{x?.otp}</b> au moment où on vous le rend.</p>}

              {x?.legs.filter((l) => l.status !== "annulee").map((l) => (
                <div key={l.id} className="space-y-1 rounded border p-2 text-sm">
                  <p><b>{l.kind === "collecte" ? "Collecte" : "Livraison"}</b> ({l.mode === "relais" ? "point relais" : "à domicile"}, {fcfa(l.fee_fcfa)}) : {LEG_STATUS[l.status]}</p>
                  <p>{l.zone}, {l.address}{l.slot_at ? ` · ${fmtSlot(l.slot_at)}` : ""}{l.mode === "relais" && l.landmark ? ` · ${l.landmark}` : ""}</p>
                  {l.courier_name && <p>Coursier : <b>{l.courier_name}</b>{l.courier_phone ? <> · <a href={`tel:${l.courier_phone}`} className="underline">{l.courier_phone}</a></> : ""}</p>}
                  {l.last_failure && <p className="font-semibold text-red-700">Dernier passage sans succès : {l.last_failure}</p>}
                  {["attente", "disponible"].includes(l.status) && !(l.kind === "collecte" && p.place !== "expediteur") && (
                    <div className="flex flex-wrap items-start gap-3">
                      {l.mode === "domicile" && d && (
                        <details className="w-full"><summary className="cursor-pointer font-semibold underline">Modifier l&apos;adresse ou le créneau</summary>
                          <form action={changeLeg} className="mt-2 space-y-2"><input type="hidden" name="leg" value={l.id} />
                            <HomeFields prefix="pick" city={l.kind === "collecte" ? d.origin : d.destination} min={l.kind === "collecte" ? dayPlus(0) : day(d.arrives_at)} max={l.kind === "collecte" ? day(d.departs_at) : day(d.arrives_at, 7)} contact="Inchangé"
                              values={{ zone: l.zone, address: l.address, landmark: l.landmark, name: l.contact_name, phone: l.contact_phone, date: l.slot_at?.slice(0, 10), hour: l.slot_at ? new Date(l.slot_at).getUTCHours() : undefined }} />
                            <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">Enregistrer</button>
                          </form>
                        </details>
                      )}
                      <form action={legToStation}><input type="hidden" name="leg" value={l.id} /><button className="font-semibold underline" type="submit">{l.kind === "collecte" ? "Je dépose moi-même en gare" : "Retrait en gare à la place"} ({fcfa(l.fee_fcfa)} rendus)</button></form>
                    </div>
                  )}
                </div>
              ))}

              {x && <ColisPhotos parcelId={p.id} photos={x.photos} />}
              <div className="flex flex-wrap items-center gap-3 text-sm">
                {p.status === "enregistre" && <Link href={`/colis/etiquette/${p.id}`} className="font-semibold underline">Étiquette à coller</Link>}
                {p.status === "enregistre" && p.place === "expediteur" && (
                  <form action={cancelParcel}><input type="hidden" name="parcel" value={p.id} />
                    <button className="rounded border border-red-600 px-3 py-1 font-bold text-red-700" type="submit">Annuler {(() => { const c = x?.legs.find((l) => l.kind === "collecte" && l.status === "prise"); return c ? `(frais de ${fcfa(Math.floor(c.fee_fcfa / 2))} pour le coursier)` : "(remboursement intégral)"; })()}</button></form>
                )}
              </div>
              {p.place !== "expediteur" && (
                <details className="text-sm">
                  <summary className="cursor-pointer font-semibold underline">Signaler un problème</summary>
                  <form action={openClaim} className="mt-2 flex flex-wrap gap-2">
                    <input type="hidden" name="parcel" value={p.id} />
                    <select name="kind" aria-label="Type de problème" className="rounded border px-2 py-1">{Object.entries(COLIS_CLAIM_LABELS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
                    <input name="description" required minLength={5} aria-label="Description" placeholder="Décrivez le problème" className="min-w-0 flex-1 rounded border px-2 py-1" />
                    <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">Envoyer</button>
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
