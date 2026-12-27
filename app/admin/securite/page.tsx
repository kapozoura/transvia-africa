import AdminNav from "@/components/AdminNav";
import AutoRefresh from "@/components/AutoRefresh";
import { createClient } from "@/lib/supabase/server";
import { INCIDENT_KINDS, VTC_LOST_LABELS, fcfa, fmtDate } from "@/lib/roles";
import { closeSos, decideIncident } from "./actions";

export const dynamic = "force-dynamic";
type Person = { full_name: string; phone: string | null };
const one = (x: unknown) => (Array.isArray(x) ? x[0] : x) as Person | null;
const Who = ({ p }: { p: Person | null }) => <><b>{p?.full_name || "Sans nom"}</b>{p?.phone ? <> (<a href={`tel:${p.phone}`} className="underline">{p.phone}</a>)</> : " (sans téléphone)"}</>;

export default async function AdminSecuritePage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const [sos, incidents, lost] = await Promise.all([
    supabase.from("sec_sos").select("id, trip_label, lat, lng, accuracy_m, created_at, updated_at, profiles(full_name, phone)").eq("status", "ouverte").order("created_at"),
    supabase.from("sec_incidents").select("id, ref, service, object_id, trip_label, by_passenger, kind, description, created_at, reporter:profiles!reporter_id(full_name, phone), target:profiles!target_id(full_name, phone)").eq("status", "ouvert").order("created_at").limit(50),
    supabase.from("vtc_lost_items").select("id, description, status, created_at, passenger:profiles!passenger_id(full_name, phone), driver:profiles!driver_id(full_name, phone)").in("status", ["declare", "retrouve"]).order("created_at").limit(50),
  ]);
  const failed = sos.error ?? incidents.error ?? lost.error;
  const max = await Promise.all((incidents.data ?? []).map(async (i) => Number((await supabase.rpc("sec_refund_max", { p_incident: i.id })).data ?? 0)));
  const carpoolIds = (incidents.data ?? []).filter((i) => i.service === "covoiturage").map((i) => i.object_id as string);
  const { data: chats } = carpoolIds.length ? await supabase.from("carpool_bookings").select("id, trip_id, passenger_id").in("id", carpoolIds) : { data: [] };
  const chat = new Map((chats ?? []).map((c) => [c.id as string, `/covoiturage/messages/${c.trip_id}?p=${c.passenger_id}`]));
  return (
    <div className="space-y-4">
      <AutoRefresh seconds={30} />
      <AdminNav current="/admin/securite" />
      <h1 className="text-2xl font-extrabold">Sécurité</h1>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {failed && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">Certaines listes n&apos;ont pas pu être chargées : {failed.message}</p>}

      <h2 className="font-bold">Alertes SOS ouvertes ({sos.data?.length ?? 0})</h2>
      {(sos.data ?? []).map((s) => (
        <form key={s.id} action={closeSos} className="space-y-2 rounded-xl border-2 border-red-600 bg-white p-4 text-sm shadow-sm">
          <input type="hidden" name="id" value={s.id} />
          <p className="text-base"><Who p={one(s.profiles)} /></p>
          <p>{s.trip_label ?? "Sans trajet indiqué"} · {fmtDate(s.created_at)}</p>
          {s.lat !== null ? <p><a href={`https://www.google.com/maps?q=${s.lat},${s.lng}`} target="_blank" rel="noreferrer" className="font-bold underline">Voir la position</a>{s.accuracy_m ? `, à ${s.accuracy_m} m près` : ""} (reçue {fmtDate(s.updated_at)})</p> : <p>Position non transmise.</p>}
          <input name="note" required maxLength={500} aria-label="Ce qui a été fait" placeholder="Ce qui a été fait (appel, secours prévenus…)" className="w-full rounded border px-3 py-2" />
          <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">Marquer comme traitée</button>
        </form>
      ))}

      <h2 className="font-bold">Signalements à traiter ({incidents.data?.length ?? 0})</h2>
      {(incidents.data ?? []).map((i, n) => (
        <form key={i.id} action={decideIncident} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <input type="hidden" name="incident" value={i.id} />
          <p className="text-base font-bold">{INCIDENT_KINDS[i.kind]} <span className="text-sm font-normal">· {i.ref} · {fmtDate(i.created_at)}</span></p>
          <p>{i.trip_label}</p>
          <p>{i.by_passenger ? "Passager" : "Conducteur"} qui signale : <Who p={one(i.reporter)} /></p>
          <p>{i.by_passenger ? "Conducteur" : "Passager"} visé : <Who p={one(i.target)} /></p>
          <p className="whitespace-pre-wrap break-words rounded bg-sand p-2">{i.description}</p>
          {i.service === "vtc" && <p><a href={`/vtc/messages/${i.object_id}`} className="font-semibold underline">Lire leurs messages</a> (page introuvable s&apos;ils ne se sont pas écrit)</p>}
          {chat.has(i.object_id) && <p><a href={chat.get(i.object_id)} className="font-semibold underline">Lire leurs messages</a></p>}
          {max[n] > 0 && (
            <>
              <label className="block font-semibold">Remboursement au passager (0 à {fcfa(max[n])})<input name="refund" type="number" min={0} max={max[n]} defaultValue={0} className="mt-1 block w-40 rounded border px-3 py-2 font-normal" /></label>
              <label className="block"><input type="checkbox" name="charge" defaultChecked className="mr-2" />Si le conducteur a déjà été payé, reprendre sur son Wallet ce qu&apos;il a reçu. Le reste est à la charge de Transvia.</label>
            </>
          )}
          <input name="note" required maxLength={500} aria-label="Motif de la décision" placeholder="Motif de la décision (visible par les personnes concernées)" className="w-full rounded border px-3 py-2" />
          <div className="flex flex-wrap gap-2">
            <button name="decision" value="confirm" className="rounded bg-green-600 px-4 py-2 font-bold text-white">Confirmer</button>
            <button name="decision" value="reject" className="rounded bg-red-600 px-4 py-2 font-bold text-white">Ne pas retenir</button>
          </div>
        </form>
      ))}
      <h2 className="font-bold">Objets perdus en VTC, pas encore rendus ({lost.data?.length ?? 0})</h2>
      {(lost.data ?? []).map((o) => (
        <section key={o.id} className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p><b>{o.description}</b> · {VTC_LOST_LABELS[o.status]} · déclaré {fmtDate(o.created_at)}</p>
          <p>Passager : <Who p={one(o.passenger)} /> · Chauffeur : <Who p={one(o.driver)} /></p>
        </section>
      ))}
      <p className="text-xs text-navy/60">Deux signalements confirmés contre un conducteur en 6 mois suspendent son rôle automatiquement. Vous pouvez le réactiver depuis Utilisateurs.</p>
    </div>
  );
}
