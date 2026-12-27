import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import TicketScanner from "@/components/TicketScanner";
import { RELAY_STATUS } from "@/lib/colis";
import SignaturePad from "@/components/SignaturePad";
import { createClient } from "@/lib/supabase/server";
import { CITIES, ROLE_STATUS, VTC_ZONES, fmtDate } from "@/lib/roles";
import { giveBack, handOver, openRelay, relayDeliver, relayReceive, saveRelay } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Point relais — Transvia Africa" };

type P = { leg_id: string; parcel_id: string; ref: string; kind: string; leg_status: string; parcel_status: string; place: string; here: boolean; who: string; weight_kg: number; departs_at: string; courier: string | null; since: string };

export default async function RelayPage({ searchParams }: { searchParams: { ref?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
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
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{relay?.name ?? "Point relais"}</h1><Link href="/colis" className="text-sm font-semibold underline">Colis</Link></div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {!active && <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">Vous avez un commerce ? Recevez et remettez des colis : 200 FCFA par colis. Le rôle « Point relais » n&apos;est pas actif ({role ? ROLE_STATUS[role.status] : "non demandé"}). Demandez-le depuis <Link href="/compte" className="underline">Mon compte</Link>.</p>}

      {relay && (
        <form action={openRelay} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <span><b>{RELAY_STATUS[relay.status]}</b>{relay.reason ? ` : ${relay.reason}` : ""} · {relay.active ? "accepte les nouveaux colis" : "fermé aux nouveaux colis"}</span>
          <button name="active" value={relay.active ? "non" : "oui"} className="rounded border px-3 py-1 font-bold">{relay.active ? "Suspendre" : "Rouvrir"}</button>
        </form>
      )}

      {relay?.status === "publie" && <TicketScanner kind="colis" />}
      {here.length > 0 && <h2 className="font-bold">Chez vous ({here.length})</h2>}
      {here.map((p) => (
        <div key={p.ref} className={card(p.ref)}>
          <p className="text-base font-bold">{p.ref} <span className="text-sm font-normal">· {p.weight_kg} kg · depuis le {fmtDate(p.since)}</span></p>
          {p.parcel_status === "annule" ? (
            <><p>Envoi annulé : à rendre à {p.who} contre son code.</p><form action={giveBack} className="flex flex-wrap gap-2"><input type="hidden" name="from" value="relais" /><input type="hidden" name="ref" value={p.ref} /><input name="otp" required inputMode="numeric" maxLength={6} aria-label="Code de l'expéditeur" placeholder="Code de l'expéditeur" className={input} /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Colis rendu</button></form></>
          ) : p.kind === "collecte" ? (
            p.leg_status === "prise" ? <form action={handOver}><input type="hidden" name="from" value="relais" /><input type="hidden" name="leg" value={p.leg_id} /><button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">Remettre au coursier {p.courier}</button></form> : <p>En attente d&apos;un coursier. Départ de l&apos;autocar : {fmtDate(p.departs_at)}.</p>
          ) : (
            <form action={relayDeliver} className="flex flex-wrap items-center gap-2"><input type="hidden" name="ref" value={p.ref} /><span>Pour <b>{p.who}</b></span><input name="otp" required inputMode="numeric" maxLength={6} aria-label="Code du destinataire" placeholder="Code du destinataire" className={input} /><SignaturePad signer={p.who} /><button className="rounded bg-green-600 px-4 py-2 font-bold text-white" type="submit">Colis remis</button></form>
          )}
          <ColisPhotos parcelId={p.parcel_id} photos={photos.get(p.ref) ?? []} />
        </div>
      ))}
      {coming.length > 0 && <h2 className="font-bold">Attendus ({coming.length})</h2>}
      {coming.map((p) => (
        <form key={p.ref} action={relayReceive} className={card(p.ref)}>
          <input type="hidden" name="ref" value={p.ref} />
          <p><b>{p.ref}</b> · {p.weight_kg} kg · {p.kind === "collecte" ? `déposé par ${p.who}, au moins 3 h avant le ${fmtDate(p.departs_at)}` : `apporté par ${p.courier}, pour ${p.who}`}</p>
          {(p.kind === "collecte" || p.leg_status === "recupere") && (
            <div className="flex flex-wrap gap-2">{p.kind === "collecte" && <input name="weight" required inputMode="decimal" aria-label="Poids pesé en kg" placeholder="Poids pesé (kg)" className={`${input} w-36`} />}<button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Colis reçu</button></div>
          )}
        </form>
      ))}
      {relay?.status === "publie" && all.length === 0 && <p className="text-sm text-navy/60">Aucun colis pour le moment.</p>}

      {active && (
        <details open={!relay || relay.status === "refuse"} className="rounded-xl bg-white p-4 text-sm shadow-sm">
          <summary className="cursor-pointer font-bold">Ma fiche</summary>
          <form action={saveRelay} className="mt-2 grid gap-2 sm:grid-cols-2">
            <label>Nom<input name="name" required minLength={2} maxLength={60} defaultValue={relay?.name} className={`${input} mt-1 block w-full`} /></label>
            <label>Ville<select name="city" defaultValue={relay?.city ?? "Abidjan"} className={`${input} mt-1 block w-full`}>{CITIES.map((c) => <option key={c}>{c}</option>)}</select></label>
            <label>Quartier à Abidjan<select name="zone" defaultValue={relay?.zone} className={`${input} mt-1 block w-full`}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select></label>
            <label>Quartier dans une autre ville<input name="zone_other" maxLength={60} defaultValue={relay && relay.city !== "Abidjan" ? relay.zone : ""} className={`${input} mt-1 block w-full`} /></label>
            <label>Adresse<input name="address" required minLength={5} maxLength={200} defaultValue={relay?.address} className={`${input} mt-1 block w-full`} /></label>
            <label>Horaires<input name="hours" required minLength={3} maxLength={80} defaultValue={relay?.hours} placeholder="Tous les jours, 8 h – 20 h" className={`${input} mt-1 block w-full`} /></label>
            <label>Téléphone<input name="phone" type="tel" required maxLength={22} defaultValue={relay?.phone} className={`${input} mt-1 block w-full`} /></label>
            <button className="self-end rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Enregistrer</button>
          </form>
          <p className="mt-2 text-xs text-navy/60">Transvia valide la fiche avant de la montrer aux clients. Changer le nom ou l&apos;adresse demande une nouvelle validation.</p>
        </details>
      )}
    </div>
  );
}
