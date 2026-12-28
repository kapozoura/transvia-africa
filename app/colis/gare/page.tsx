import { getTr } from "@/lib/langue";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import CodeFromQr from "@/components/CodeFromQr";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import TicketScanner from "@/components/TicketScanner";
import { ARRIVAL_LABELS } from "@/lib/colis";
import SignaturePad from "@/components/SignaturePad";
import { createClient } from "@/lib/supabase/server";
import { BUS_DEPARTURE_LABELS, COLIS_PLACE_LABELS, COLIS_STATUS_LABELS } from "@/lib/roles";
import { checkArrival, deliverParcel, giveBack, handOver, receiveParcel, takeBack } from "../actions";

export const dynamic = "force-dynamic";

type M = {
  id: string; ref: string; recipient_name: string; recipient_phone: string; weight_kg: number; service: string; status: string; place: string; pickup_mode: string; delivery_mode: string; arrival_state: string | null; shelf: string | null;
  leg_id: string | null; leg_status: string | null; leg_zone: string | null; courier: string | null;
};

export default async function GarePage({ searchParams }: { searchParams: { ref?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate } = getTr();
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
        <p><Link href={`/colis/gare?ref=${r.ref}`} className="font-bold underline">{r.ref}</Link> · {r.recipient_name} ({r.recipient_phone}) · {r.weight_kg} kg{r.service.includes("fragile") ? " · FRAGILE" : ""}{r.shelf ? ` ${tr("· rangé en", "· stored in")} ${r.shelf}` : ""}</p>
        <p className="text-xs"><b>{tx(COLIS_STATUS_LABELS[r.status])}</b>, {tx(COLIS_PLACE_LABELS[r.place])}{r.arrival_state ? ` · ${tx(ARRIVAL_LABELS[r.arrival_state])}` : ""}{r.leg_status ? ` · ${r.status === "enregistre" ? "collecte" : "livraison"} ${r.leg_zone}${r.courier ? `${tr(", coursier", ", courier")} ${r.courier}` : r.leg_status === "disponible" ? tr(", recherche d'un coursier", ", looking for a courier") : ""}` : ""}</p>
        {status === "programme" && r.status === "enregistre" && r.place !== "relais_depart" && (
          <form action={receiveParcel} className="flex flex-wrap items-center gap-2">{hidden}
            <input name="weight" required inputMode="decimal" aria-label={tr("Poids pesé en kg", "Weight in kg")} placeholder={tr("Poids pesé (kg)", "Weight (kg)")} className={`${input} w-36`} />
            <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{coming ? `${tr("Réceptionner de", "Receive from")} ${r.courier}` : tr("Réceptionner", "Receive")}</button>
          </form>
        )}
        {r.status === "arrive" && r.place === "gare_arrivee" && (
          <>
            {(!r.arrival_state || r.arrival_state === "manquant") && (
              <form action={checkArrival} className="flex flex-wrap items-center gap-2">{hidden}
                <input name="shelf" maxLength={20} aria-label={tr("Rangement", "Storage place")} placeholder={tr("Rangement (A3)", "Storage (A3)")} className={`${input} w-32`} />
                <button name="state" value="bon" className="rounded bg-green-700 px-3 py-1 font-bold text-white">{tr("Bon état", "Good condition")}</button><button name="state" value="abime" className="rounded border border-red-600 px-3 py-1 font-bold text-red-700">{tr("Abîmé", "Damaged")}</button>{!r.arrival_state && <button name="state" value="manquant" className="rounded border px-3 py-1 font-bold">{tr("Manquant", "Missing")}</button>}
              </form>
            )}
            {r.arrival_state !== "manquant" && r.leg_status === "prise" && <form action={handOver}><input type="hidden" name="leg" value={r.leg_id!} /><button className="rounded bg-amber px-3 py-1 font-bold text-navy" type="submit">{tr("Remettre au coursier", "Hand to the courier")} {r.courier}</button></form>}
            {r.arrival_state !== "manquant" && (
              <form action={deliverParcel} className="flex flex-wrap items-center gap-2">{hidden}
                <input name="otp" required inputMode="numeric" maxLength={6} aria-label={tr("Code de retrait", "Pick-up code")} placeholder={tr("Code du destinataire", "Recipient's code")} className={`${input} w-44`} />
                <SignaturePad signer={r.recipient_name} />
                <button className="rounded bg-green-700 px-3 py-2 font-bold text-white" type="submit">{tr("Remettre au destinataire", "Hand to the recipient")}</button>
              </form>
            )}
          </>
        )}
        {r.leg_status === "retour" && <form action={takeBack} className="flex flex-wrap items-center gap-2"><input type="hidden" name="leg" value={r.leg_id!} /><input name="shelf" maxLength={20} aria-label={tr("Rangement", "Storage place")} placeholder={tr("Rangement", "Storage place")} className={`${input} w-32`} /><button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Reprendre du coursier", "Take back from the courier")} {r.courier}</button></form>}
        {r.status === "annule" && (
          <form action={giveBack} className="flex flex-wrap items-center gap-2">{hidden}<input type="hidden" name="from" value="gare" /><input name="otp" required inputMode="numeric" maxLength={6} aria-label={tr("Code de l'expéditeur", "Sender's code")} placeholder={tr("Code de l'expéditeur", "Sender's code")} className={`${input} w-44`} /><button className="rounded border px-3 py-1 font-bold" type="submit">{tr("Rendre à l'expéditeur", "Return to the sender")}</button></form>
        )}
      </li>
    );
  };

  return (
    <div className="space-y-5">
      {!ref && <AutoRefresh seconds={30} />}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Colis — espace gare", "Parcels: station space")}</h1>
        <Link href="/colis/reclamations" className="text-sm font-semibold underline">{tr("Réclamations", "Claims")}</Link>
        <Link href="/autocar/compagnie" className="text-sm font-semibold underline">{tr("Espace compagnie", "Company space")}</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.ref && <CodeFromQr parcel={searchParams.ref.toUpperCase()} />}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {deps.length === 0 && <p className="text-sm text-navy/70">{tr("Aucun départ. Cet espace est réservé aux compagnies Autocar, à leurs agents de gare et à leurs chauffeurs.", "No departure. This space is for coach companies, their station agents and their drivers.")}</p>}
      {deps.length > 0 && (
        <>
          <form className="flex flex-wrap gap-2"><input name="ref" defaultValue={ref} aria-label={tr("Code du colis", "Parcel code")} placeholder={tr("Code du colis (TVC-…)", "Parcel code (TVC-…)")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" /><button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Trouver", "Find")}</button>{ref && <Link href="/colis/gare" className="self-center text-sm underline">{tr("Tout voir", "See all")}</Link>}</form>
          {!ref && <TicketScanner kind="colis" />}
        </>
      )}
      {ref && !found && <p className="rounded bg-amber/20 p-3 text-sm font-semibold">{ref} {tr("n'est dans aucun de vos départs récents : vérifiez le code, ou c'est le colis d'une autre compagnie.", "is not on any of your recent departures: check the code, or it is another company's parcel.")}</p>}
      {found && <section className="rounded-xl bg-white p-4 shadow-sm"><ColisPhotos parcelId={found.id} photos={photos} /></section>}
      {shown.map((d) => {
        const all = rows.get(d.id)!;
        const list = ref ? all.filter((r) => r.ref === ref) : all;
        const unchecked = d.status === "termine" ? all.filter((r) => r.status === "arrive" && r.place === "gare_arrivee" && !r.arrival_state).length : 0;
        const missing = all.filter((r) => r.arrival_state === "manquant").length;
        return (
          <section key={d.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <p className="text-base font-bold">{d.origin} → {d.destination} <span className="text-xs font-normal">({tx(BUS_DEPARTURE_LABELS[d.status])})</span></p>
            <p className="text-navy/70">{d.status === "en_route" ? `${tr("Attendu à", "Expected in")} ${d.destination} : ${fmtDate(new Date(Date.parse(d.arrives_at) + d.delay_min * 60000).toISOString())}` : fmtDate(d.departs_at)} · {all.length} {tr("colis ·", "parcels ·")} {all.reduce((t, r) => t + Number(r.weight_kg), 0).toLocaleString("fr-FR")} kg</p>
            {unchecked > 0 && <p className="font-semibold text-amber-700">{unchecked} {tr("colis à contrôler à la descente.", "parcels to check when unloading.")}</p>}
            {missing > 0 && <p className="font-semibold text-red-700">{missing} {tr("colis manquant(s) : l'équipe Transvia et l'expéditeur sont prévenus.", "parcel(s) missing: the Transvia team and the sender have been notified.")}</p>}
            <ul className="divide-y">{list.map((r) => <Row key={r.ref} r={r} dep={d.id} status={d.status} />)}</ul>
          </section>
        );
      })}
      <p className="text-xs text-navy/70">{tr("Le colis passe « en transit » quand le départ démarre et « arrivé » quand le trajet est terminé (espace chauffeur Autocar). Ne remettez jamais un colis sans le code.", "The parcel becomes “in transit” when the departure starts and “arrived” when the trip is finished (Coach driver space). Never hand over a parcel without the code.")}</p>
    </div>
  );
}
