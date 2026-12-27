import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import { LEG_FAILURES, VEHICLES, fmtSlot } from "@/lib/colis";
import SignaturePad from "@/components/SignaturePad";
import { createClient } from "@/lib/supabase/server";
import { CITIES, COLIS_SERVICE_LABELS, ROLE_STATUS, VTC_ZONES, fcfa, fmtDate } from "@/lib/roles";
import { courierOnline, deliverHome, failDelivery, giveBack, pickParcel, saveCourier, takeMission, untakeMission } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Espace coursier — Transvia Africa" };

type Mission = { id: string; kind: string; mode: string; zone: string; weight_kg: number; fragile: boolean; slot_at: string | null; departs_at: string; net_fcfa: number; near: boolean };
type Mine = {
  id: string; parcel_id: string; ref: string; kind: string; mode: string; status: string; zone: string; address: string; landmark: string | null; contact_name: string; contact_phone: string; slot_at: string | null; weight_kg: number; service: string;
  departs_at: string; trip: string; company: string; station: string | null; attempts: number; last_failure: string | null; net_fcfa: number; arrival_state: string | null; to_return: boolean;
};
type Stat = { period: string; missions: number; net_fcfa: number; failed: number };

export default async function CourierPage({ searchParams }: { searchParams: { ref?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: role }, { data: me }, { data: open }, { data: mineRows }, { data: stats }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "coursier").maybeSingle(),
    supabase.from("colis_couriers").select("city, zone, vehicle, plate, online").eq("profile_id", user!.id).maybeSingle(),
    supabase.rpc("colis_missions"), supabase.rpc("colis_my_missions"), supabase.rpc("colis_courier_stats"),
  ]);
  const active = role?.status === "actif";
  const mine = ((mineRows ?? []) as Mine[]).sort((a, b) => Number(b.ref === searchParams.ref) - Number(a.ref === searchParams.ref));
  const held = mine.filter((m) => ["recupere", "retour"].includes(m.status));
  const photos = new Map(await Promise.all(mine.map(async (m) => [m.id, ((await supabase.rpc("colis_photo_list", { p_parcel: m.parcel_id })).data ?? []) as Photo[]] as const)));
  const load = mine.filter((m) => !m.to_return).reduce((t, m) => t + Number(m.weight_kg), 0);
  const input = "rounded border px-2 py-2";

  return (
    <div className="space-y-5">
      {active && <AutoRefresh seconds={20} />}
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">Espace coursier</h1><Link href="/colis" className="text-sm font-semibold underline">Colis</Link></div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {!active && <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">Le rôle « Coursier » n&apos;est pas actif ({role ? ROLE_STATUS[role.status] : "non demandé"}). Demandez-le depuis <Link href="/compte" className="underline">Mon compte</Link> avec votre permis, la carte grise et l&apos;assurance.</p>}

      {active && me && (
        <form action={courierOnline} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
          <span className={me.online ? "font-bold text-green-700" : "font-bold"}>{me.online ? "● En ligne" : "Hors ligne"} — {me.zone}, {me.city} · {me.plate}</span>
          <button name="online" value={me.online ? "non" : "oui"} className={me.online ? "rounded border px-3 py-1 font-bold" : "rounded bg-green-600 px-4 py-2 font-bold text-white"}>{me.online ? "Passer hors ligne" : "Passer en ligne"}</button>
        </form>
      )}

      {mine.length > 0 && (
        <section className="space-y-3">
          <h2 className="font-bold">Mes missions ({mine.length}) · {load.toLocaleString("fr-FR")} kg · {held.length} colis en main</h2>
          {mine.map((m) => {
            const maps = `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(`${m.address}, ${m.zone}, ${m.trip.split(" → ")[m.kind === "collecte" ? 0 : 1]}, Côte d'Ivoire`)}`;
            const station = `gare ${m.company}${m.station ? `, ${m.station}` : ""}`;
            return (
              <div key={m.id} className={`space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm ${m.ref === searchParams.ref ? "border-2 border-amber" : ""}`}>
                <p className="text-base font-bold">{m.to_return ? "À rendre à l'expéditeur" : m.kind === "collecte" ? "Collecte" : "Livraison"} · {m.ref} <span className="text-sm font-normal">· {m.weight_kg} kg · {COLIS_SERVICE_LABELS[m.service]} · {m.to_return ? "non payée" : fcfa(m.net_fcfa)}</span></p>
                <p><b>{m.mode === "relais" ? "Point relais" : m.contact_name}</b> · {m.zone}, {m.address}{m.landmark ? ` · ${m.landmark}` : ""}</p>
                <p className="flex flex-wrap gap-3"><a href={`tel:${m.contact_phone}`} className="font-semibold underline">Appeler {m.contact_phone}</a><a href={maps} target="_blank" rel="noreferrer" className="font-semibold underline">Voir sur la carte</a></p>
                {m.slot_at && <p>Créneau : <b>{fmtSlot(m.slot_at)}</b></p>}
                {!m.to_return && !(m.kind === "livraison" && m.status === "recupere") && <p>{m.status === "retour" ? `À rapporter : ${station}` : m.kind === "collecte" ? `À déposer : ${station}, avant ${fmtDate(new Date(Date.parse(m.departs_at) - 3600000).toISOString())}` : `À prendre : ${station}`} ({m.trip})</p>}

                {m.to_return ? (
                  <form action={giveBack} className="flex flex-wrap gap-2"><input type="hidden" name="from" value="coursier" /><input type="hidden" name="ref" value={m.ref} /><input name="otp" required inputMode="numeric" maxLength={6} aria-label="Code de l'expéditeur" placeholder="Code de l'expéditeur" className={input} /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Colis rendu</button></form>
                ) : m.status === "prise" ? (
                  <>
                    {m.kind === "collecte" && m.mode === "domicile" && (
                      <form action={pickParcel} className="flex flex-wrap gap-2"><input type="hidden" name="leg" value={m.id} />
                        <input name="weight" required inputMode="decimal" aria-label="Poids pesé en kg" placeholder="Poids pesé (kg)" className={`${input} w-36`} /><input name="code" required inputMode="numeric" maxLength={4} aria-label="Code de collecte" placeholder="Code de collecte" className={`${input} w-36`} />
                        <button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">J&apos;ai le colis</button>
                      </form>
                    )}
                    {m.kind === "collecte" && m.mode === "relais" && <p>Présentez-vous au point relais : il confirme la remise du colis {m.ref}.</p>}
                    {m.kind === "livraison" && <p>Présentez-vous à la gare : l&apos;agent confirme la remise du colis {m.ref}.</p>}
                    <form action={untakeMission}><input type="hidden" name="leg" value={m.id} /><button className="font-semibold underline" type="submit">Renoncer à cette mission</button></form>
                  </>
                ) : m.kind === "collecte" ? <p className="font-semibold">Colis en main. À la gare, l&apos;agent le pèse et vous êtes payé.</p>
                  : m.mode === "relais" ? <p className="font-semibold">Colis en main. Au point relais, la personne confirme la réception et vous êtes payé.</p>
                  : (
                  <>
                    <form action={deliverHome} className="flex flex-wrap gap-2"><input type="hidden" name="leg" value={m.id} /><input name="otp" required inputMode="numeric" maxLength={6} aria-label="Code du destinataire" placeholder="Code du destinataire" className={input} /><SignaturePad signer={m.contact_name} /><button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">Colis livré</button></form>
                    {m.last_failure && <p className="font-semibold text-red-700">Passage {m.attempts} : {m.last_failure}</p>}
                    {m.status === "retour" ? <p className="font-semibold">Rapportez ce colis à la gare : l&apos;agent confirme et vous êtes payé.</p> : (
                      <form action={failDelivery} className="flex flex-wrap gap-2"><input type="hidden" name="leg" value={m.id} /><select name="reason" aria-label="Motif" className={input}>{Object.entries(LEG_FAILURES).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select><button className="rounded border border-red-600 px-3 py-2 font-bold text-red-700" type="submit">Livraison impossible</button></form>
                    )}
                  </>
                )}
                <ColisPhotos parcelId={m.parcel_id} photos={photos.get(m.id) ?? []} />
              </div>
            );
          })}
        </section>
      )}

      {active && me && (
        <section className="space-y-2">
          <h2 className="font-bold">Missions à prendre à {me.city} ({(open ?? []).length})</h2>
          {(open ?? []).length === 0 && <p className="text-sm text-navy/60">Aucune mission pour le moment. La liste se met à jour toute seule.</p>}
          {((open ?? []) as Mission[]).map((m) => (
            <form key={m.id} action={takeMission} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
              <input type="hidden" name="leg" value={m.id} />
              <div>
                <p className="font-bold">{m.kind === "collecte" ? `Collecte : ${m.zone} → gare` : `Livraison : gare → ${m.zone}`}{m.near ? " · votre quartier" : ""}</p>
                <p>{m.mode === "relais" ? "Point relais" : "À domicile"} · {m.weight_kg} kg{m.fragile ? " · fragile" : ""} · {m.slot_at ? fmtSlot(m.slot_at) : m.kind === "collecte" ? `avant ${fmtDate(new Date(Date.parse(m.departs_at) - 3600000).toISOString())}` : "dès que possible"}</p>
                <p>Vous gagnez <b>{fcfa(m.net_fcfa)}</b></p>
              </div>
              <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Accepter</button>
            </form>
          ))}
        </section>
      )}

      {active && (
        <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="text-base font-bold">Mes gains</h2>
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-4">{((stats ?? []) as Stat[]).map((s) => <div key={s.period} className="rounded bg-sand p-2"><p className="text-xs">{s.period}</p><p className="font-extrabold">{fcfa(s.net_fcfa)}</p><p className="text-xs">{s.missions} mission(s){s.failed > 0 ? `, ${s.failed} non livrée(s)` : ""}</p></div>)}</div>
          <details open={!me}><summary className="cursor-pointer font-semibold">{me ? "Modifier ma ville ou mon véhicule" : "Ma ville et mon véhicule"}</summary>
            <form action={saveCourier} className="mt-2 grid gap-2 sm:grid-cols-2">
              <label>Ville<select name="city" defaultValue={me?.city ?? "Abidjan"} className={`${input} mt-1 block w-full`}>{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
              <label>Quartier à Abidjan<select name="zone" defaultValue={me?.zone} className={`${input} mt-1 block w-full`}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label>
              <label>Quartier dans une autre ville<input name="zone_other" maxLength={60} defaultValue={me && me.city !== "Abidjan" ? me.zone : ""} className={`${input} mt-1 block w-full`} /></label>
              <label>Véhicule<select name="vehicle" defaultValue={me?.vehicle ?? "moto"} className={`${input} mt-1 block w-full`}>{Object.entries(VEHICLES).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
              <label>Plaque<input name="plate" required minLength={3} maxLength={20} defaultValue={me?.plate} className={`${input} mt-1 block w-full`} /></label>
              <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Enregistrer</button>
            </form>
          </details>
          <p className="text-xs text-navy/60">Vous recevez le prix payé par le client moins 12 % pour Transvia, et moins 200 FCFA quand un point relais intervient. Une livraison impossible après deux passages est payée au retour en gare.</p>
        </section>
      )}
    </div>
  );
}
