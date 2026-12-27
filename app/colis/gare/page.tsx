import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import TicketScanner from "@/components/TicketScanner";
import { ARRIVAL_LABELS } from "@/lib/colis";
import SignaturePad from "@/components/SignaturePad";
import { createClient } from "@/lib/supabase/server";
import { BUS_DEPARTURE_LABELS, COLIS_PLACE_LABELS, COLIS_STATUS_LABELS, fmtDate } from "@/lib/roles";
import { checkArrival, deliverParcel, giveBack, handOver, receiveParcel, takeBack } from "../actions";

export const dynamic = "force-dynamic";

type M = {
  id: string; ref: string; recipient_name: string; recipient_phone: string; weight_kg: number; service: string; status: string; place: string; pickup_mode: string; delivery_mode: string; arrival_state: string | null; shelf: string | null;
  leg_id: string | null; leg_status: string | null; leg_zone: string | null; courier: string | null;
};

export default async function GarePage({ searchParams }: { searchParams: { ref?: string; ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const { data: spaces } = await supabase.rpc("bus_my_space");
  const company = ((spaces ?? []) as { id: string }[])[0];
  const filter = company ? `company_id.eq.${company.id},driver_id.eq.${user!.id}` : `driver_id.eq.${user!.id}`;
  const base = () => supabase.from("bus_departures").select("id, origin, destination, departs_at, arrives_at, delay_min, status").or(filter);
  const [{ data: next }, { data: past }] = await Promise.all([
    base().in("status", ["programme", "en_route"]).order("departs_at").limit(15),
    base().in("status", ["termine", "annule"]).order("departs_at", { ascending: false }).limit(15),
  ]);
  const deps = [...(next ?? []), ...(past ?? [])];
  const rows = new Map(await Promise.all(deps.map(async (d) => [d.id as string, ((await supabase.rpc("colis_manifest", { p_departure: d.id })).data ?? []) as M[]] as const)));
  const ref = (searchParams.ref ?? "").toUpperCase();
  const found = ref ? [...rows.values()].flat().find((r) => r.ref === ref) : undefined;
  const photos = found ? (((await supabase.rpc("colis_photo_list", { p_parcel: found.id })).data ?? []) as Photo[]) : [];
  const shown = deps.filter((d) => (ref ? rows.get(d.id)!.some((r) => r.ref === ref) : rows.get(d.id)!.length > 0 || d.status === "programme"));
  const input = "rounded border px-2 py-1";

  const Row = ({ r, dep, status }: { r: M; dep: string; status: string }) => {
    const hidden = <><input type="hidden" name="departure" value={dep} /><input type="hidden" name="ref" value={r.ref} /></>;
    const coming = r.leg_status === "recupere" && r.status === "enregistre";
    return (
      <li className="space-y-2 py-2">
        <p><Link href={`/colis/gare?ref=${r.ref}`} className="font-bold underline">{r.ref}</Link> · {r.recipient_name} ({r.recipient_phone}) · {r.weight_kg} kg{r.service.includes("fragile") ? " · FRAGILE" : ""}{r.shelf ? ` · rangé en ${r.shelf}` : ""}</p>
        <p className="text-xs"><b>{COLIS_STATUS_LABELS[r.status]}</b>, {COLIS_PLACE_LABELS[r.place]}{r.arrival_state ? ` · ${ARRIVAL_LABELS[r.arrival_state]}` : ""}{r.leg_status ? ` · ${r.status === "enregistre" ? "collecte" : "livraison"} ${r.leg_zone}${r.courier ? `, coursier ${r.courier}` : r.leg_status === "disponible" ? ", recherche d'un coursier" : ""}` : ""}</p>
        {status === "programme" && r.status === "enregistre" && r.place !== "relais_depart" && (
          <form action={receiveParcel} className="flex flex-wrap items-center gap-2">{hidden}
            <input name="weight" required inputMode="decimal" aria-label="Poids pesé en kg" placeholder="Poids pesé (kg)" className={`${input} w-36`} />
            <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{coming ? `Réceptionner de ${r.courier}` : "Réceptionner"}</button>
          </form>
        )}
        {r.status === "arrive" && r.place === "gare_arrivee" && (
          <>
            {(!r.arrival_state || r.arrival_state === "manquant") && (
              <form action={checkArrival} className="flex flex-wrap items-center gap-2">{hidden}
                <input name="shelf" maxLength={20} aria-label="Rangement" placeholder="Rangement (A3)" className={`${input} w-32`} />
                <button name="state" value="bon" className="rounded bg-green-600 px-3 py-1 font-bold text-white">Bon état</button><button name="state" value="abime" className="rounded border border-red-600 px-3 py-1 font-bold text-red-700">Abîmé</button>{!r.arrival_state && <button name="state" value="manquant" className="rounded border px-3 py-1 font-bold">Manquant</button>}
              </form>
            )}
            {r.arrival_state !== "manquant" && r.leg_status === "prise" && <form action={handOver}><input type="hidden" name="leg" value={r.leg_id!} /><button className="rounded bg-amber px-3 py-1 font-bold text-navy" type="submit">Remettre au coursier {r.courier}</button></form>}
            {r.arrival_state !== "manquant" && (
              <form action={deliverParcel} className="flex flex-wrap items-center gap-2">{hidden}
                <input name="otp" required inputMode="numeric" maxLength={6} aria-label="Code de retrait" placeholder="Code du destinataire" className={`${input} w-44`} />
                <SignaturePad signer={r.recipient_name} />
                <button className="rounded bg-green-600 px-3 py-2 font-bold text-white" type="submit">Remettre au destinataire</button>
              </form>
            )}
          </>
        )}
        {r.leg_status === "retour" && <form action={takeBack} className="flex flex-wrap items-center gap-2"><input type="hidden" name="leg" value={r.leg_id!} /><input name="shelf" maxLength={20} aria-label="Rangement" placeholder="Rangement" className={`${input} w-32`} /><button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">Reprendre du coursier {r.courier}</button></form>}
        {r.status === "annule" && (
          <form action={giveBack} className="flex flex-wrap items-center gap-2">{hidden}<input type="hidden" name="from" value="gare" /><input name="otp" required inputMode="numeric" maxLength={6} aria-label="Code de l'expéditeur" placeholder="Code de l'expéditeur" className={`${input} w-44`} /><button className="rounded border px-3 py-1 font-bold" type="submit">Rendre à l&apos;expéditeur</button></form>
        )}
      </li>
    );
  };

  return (
    <div className="space-y-5">
      {!ref && <AutoRefresh seconds={30} />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">Colis — espace gare</h1>
        <Link href="/autocar/compagnie" className="text-sm font-semibold underline">Espace compagnie</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {deps.length === 0 && <p className="text-sm text-navy/60">Aucun départ. Cet espace est réservé aux compagnies Autocar, à leurs agents de gare et à leurs chauffeurs.</p>}
      {deps.length > 0 && (
        <>
          <form className="flex gap-2"><input name="ref" defaultValue={ref} aria-label="Code du colis" placeholder="Code du colis (TVC-…)" className="min-w-0 flex-1 rounded border px-3 py-2" /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Trouver</button>{ref && <Link href="/colis/gare" className="self-center text-sm underline">Tout voir</Link>}</form>
          {!ref && <TicketScanner kind="colis" />}
        </>
      )}
      {ref && !found && <p className="rounded bg-amber/20 p-3 text-sm font-semibold">{ref} n&apos;est dans aucun de vos départs récents : vérifiez le code, ou c&apos;est le colis d&apos;une autre compagnie.</p>}
      {found && <section className="rounded-xl bg-white p-4 shadow-sm"><ColisPhotos parcelId={found.id} photos={photos} /></section>}
      {shown.map((d) => {
        const all = rows.get(d.id)!;
        const list = ref ? all.filter((r) => r.ref === ref) : all;
        const unchecked = d.status === "termine" ? all.filter((r) => r.status === "arrive" && r.place === "gare_arrivee" && !r.arrival_state).length : 0;
        const missing = all.filter((r) => r.arrival_state === "manquant").length;
        return (
          <section key={d.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <p className="text-base font-bold">{d.origin} → {d.destination} <span className="text-xs font-normal">({BUS_DEPARTURE_LABELS[d.status]})</span></p>
            <p className="text-navy/70">{d.status === "en_route" ? `Attendu à ${d.destination} : ${fmtDate(new Date(Date.parse(d.arrives_at) + d.delay_min * 60000).toISOString())}` : fmtDate(d.departs_at)} · {all.length} colis · {all.reduce((t, r) => t + Number(r.weight_kg), 0).toLocaleString("fr-FR")} kg</p>
            {unchecked > 0 && <p className="font-semibold text-amber-700">{unchecked} colis à contrôler à la descente.</p>}
            {missing > 0 && <p className="font-semibold text-red-700">{missing} colis manquant(s) : l&apos;équipe Transvia et l&apos;expéditeur sont prévenus.</p>}
            <ul className="divide-y">{list.map((r) => <Row key={r.ref} r={r} dep={d.id} status={d.status} />)}</ul>
          </section>
        );
      })}
      <p className="text-xs text-navy/60">Le colis passe « en transit » quand le départ démarre et « arrivé » quand le trajet est terminé (espace chauffeur Autocar). Ne remettez jamais un colis sans le code.</p>
    </div>
  );
}
