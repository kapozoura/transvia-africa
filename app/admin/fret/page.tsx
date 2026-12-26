import AdminNav from "@/components/AdminNav";
import ColisPhotos, { type Photo } from "@/components/ColisPhotos";
import { num } from "@/lib/fret";
import { FRET_CLAIM_LABELS, FRET_STATUS_LABELS, fcfa, fmtDate, fmtDay } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { decideFretClaim } from "./actions";

export const dynamic = "force-dynamic";
type Claim = {
  id: string; ref: string; by_shipper: boolean; kind: string; description: string; created_at: string; mission_id: string; mission_ref: string; trip: string; pickup_date: string; mission_status: string; held: boolean; price_fcfa: number; refund_max: number;
  weight_kg: number; measured_weight_kg: number | null; client: string; client_phone: string | null; carrier: string; carrier_phone: string | null; driver: string; driver_phone: string | null; carrier_claims: number; other_open: boolean;
};
const Tel = ({ n }: { n: string | null }) => (n ? <> (<a href={`tel:${n}`} className="underline">{n}</a>)</> : null);

export default async function AdminFretPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const { data, error } = await supabase.rpc("fret_claims_open");
  const claims = (data ?? []) as Claim[];
  const photos = await Promise.all(claims.map(async (k) => ((await supabase.rpc("fret_photo_list", { p_mission: k.mission_id })).data ?? []) as Photo[]));
  return (
    <div className="space-y-4">
      <AdminNav current="/admin/fret" />
      <h1 className="text-2xl font-extrabold">Litiges Fret ({claims.length})</h1>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">La liste n&apos;a pas pu être chargée : {error.message}</p>}
      {!error && claims.length === 0 && <p className="text-sm">Aucun litige à traiter.</p>}
      {claims.map((k, i) => {
        const running = k.mission_status === "acceptee" || k.mission_status === "en_cours";
        return (
          <section key={k.id} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <p className="text-base font-bold">{FRET_CLAIM_LABELS[k.kind]} <span className="text-sm font-normal">· {k.ref} · ouvert par {k.by_shipper ? "le client" : "le transporteur"} · {fmtDate(k.created_at)}</span></p>
            <p>{k.trip} ({k.mission_ref}) · enlèvement le {fmtDay(k.pickup_date)} · {FRET_STATUS_LABELS[k.mission_status]} · {fcfa(k.price_fcfa)}{k.held ? " · argent encore gardé" : ""}</p>
            <p>Poids déclaré {num(k.weight_kg)} kg{k.measured_weight_kg ? `, constaté ${num(k.measured_weight_kg)} kg` : ""}</p>
            <p>Client : <b>{k.client}</b><Tel n={k.client_phone} /> · Transporteur : <b>{k.carrier}</b><Tel n={k.carrier_phone} /> · Chauffeur : <b>{k.driver}</b><Tel n={k.driver_phone} /></p>
            {k.carrier_claims > 0 && <p className="font-semibold text-red-700">{k.carrier_claims} litige(s) déjà accepté(s) contre ce transporteur en 6 mois.</p>}
            {k.other_open && <p className="font-semibold">L&apos;autre partie a aussi ouvert un litige sur cette mission.</p>}
            <p className="whitespace-pre-wrap break-words rounded bg-sand p-2">{k.description}</p>
            <ColisPhotos service="fret" parcelId={k.mission_id} photos={photos[i]} />
            <form action={decideFretClaim} className="space-y-2 border-t pt-2">
              <input type="hidden" name="claim" value={k.id} />
              <label className="block font-semibold">Remboursement au client (0 à {fcfa(k.refund_max)})<input name="refund" type="number" min={0} max={k.refund_max} defaultValue={0} className="mt-1 block w-44 rounded border px-3 py-2 font-normal" /></label>
              {running && <label className="block"><input type="checkbox" name="end" className="mr-2" />Clore la mission : le client reçoit le remboursement ci-dessus, le transporteur reçoit le reste. Sans cette case, la mission continue.</label>}
              {!running && !k.held && <label className="block"><input type="checkbox" name="charge" defaultChecked className="mr-2" />Reprendre ce montant sur le Wallet du transporteur, dans la limite de ce qu&apos;il a reçu. Le reste est à la charge de Transvia.</label>}
              <input name="note" required maxLength={500} aria-label="Motif de la décision" placeholder="Motif de la décision (visible par les deux parties)" className="w-full rounded border px-3 py-2" />
              <div className="flex flex-wrap gap-2">
                <button name="decision" value="accept" className="rounded bg-green-600 px-4 py-2 font-bold text-white">Accepter le litige</button>
                <button name="decision" value="reject" className="rounded bg-red-600 px-4 py-2 font-bold text-white">Ne pas retenir</button>
              </div>
            </form>
          </section>
        );
      })}
    </div>
  );
}
