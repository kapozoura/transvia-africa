import { getTr } from "@/lib/langue";
import Link from "next/link";
import { createClient } from "@/lib/supabase/server";
import { TP_KIND_LABELS, TP_LINE_STATUS_LABELS, TP_MODE_LABELS, VTC_ZONES } from "@/lib/roles";
import { addController, liftAlert, publishAlert, removeController, saveOperator, submitLine, updateLine } from "../actions";

export const dynamic = "force-dynamic";

type Stop = { seq: number; name: string; zone: string; offset_min: number };

export default async function OperateurPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fcfa } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("tp_sweep");
  const uid = user!.id;
  const [{ data: role }, { data: op }, { data: lineRows }, { data: passes }, { data: controllers }] = await Promise.all([
    supabase.from("profile_roles").select("status").eq("profile_id", uid).eq("role", "operateur_tp").eq("status", "actif").limit(1),
    supabase.from("tp_operators").select("name, day_fcfa, week_fcfa, month_fcfa").eq("profile_id", uid).maybeSingle(),
    supabase.from("tp_lines").select("id, code, mode, official, first_time, last_time, frequency_min, weekend, fare_fcfa, status, reason, active, tp_stops(seq, name, zone, offset_min), tp_alerts(id, disruption, message)").eq("operator_id", uid).order("code"),
    supabase.from("tp_passes").select("kind, status, settled, price_fcfa, net_fcfa").eq("operator_id", uid).order("created_at", { ascending: false }).limit(1000),
    supabase.from("tp_controllers").select("profile_id, full_name").eq("operator_id", uid).order("created_at"),
  ]);
  const hasRole = (role ?? []).length > 0;
  const lines = lineRows ?? [];
  const sold = (passes ?? []).filter((p) => p.status !== "rembourse");
  const net = sold.reduce((s, p) => s + p.net_fcfa, 0);
  const waiting = sold.filter((p) => !p.settled).reduce((s, p) => s + p.price_fcfa, 0);
  const field = "rounded border px-2 py-1";
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Espace opérateur", "Operator space")}</h1>
        <div className="flex gap-3 text-sm font-semibold"><Link href="/transports" className="underline">{tr("Horaires", "Opening hours")}</Link><Link href="/transports/controle" className="underline">{tr("Contrôle", "Inspection")}</Link></div>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {!hasRole ? (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Le rôle « Opérateur de transport public » n'est pas actif. Demandez-le depuis", "The “Public transport operator” role is not active. Request it from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link> {tr("; l'équipe Transvia le valide après vérification.", "; the Transvia team approves it after checking.")}</p>
      ) : (
        <>
          <form action={saveOperator} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
            <h2 className="font-bold">{tr("Mon réseau", "My network")}</h2>
            <label className="block text-sm">{tr("Nom affiché aux voyageurs", "Name shown to passengers")}<input name="name" required minLength={2} defaultValue={op?.name ?? ""} className={`${field} mt-1 block w-full`} /></label>
            <div className="flex flex-wrap gap-3 text-sm">
              {([["day", tr("Pass journée", "Day pass"), op?.day_fcfa], ["week", tr("Pass 7 jours", "7-day pass"), op?.week_fcfa], ["month", tr("Pass 30 jours", "30-day pass"), op?.month_fcfa]] as [string, string, number | null | undefined][]).map(([k, l, v]) => (
                <label key={k}>{tx(l)} (FCFA)<input name={k} type="number" min={100} max={200000} defaultValue={v ?? ""} className={`${field} mt-1 block w-32`} /></label>
              ))}
            </div>
            <p className="text-xs text-navy/70">{tr("Laissez un prix vide si vous ne proposez pas ce pass.", "Leave a price empty if you do not offer that pass.")}</p>
            <button className="rounded bg-navy px-4 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
          </form>

          {op && (
            <>
              <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
                <h2 className="text-base font-bold">{tr("Ventes", "Sales")}</h2>
                <p>{sold.length} {tr(sold.length > 1 ? "titres vendus" : "titre vendu", sold.length > 1 ? "tickets sold" : "ticket sold")} · <b>{fcfa(net)}</b> {tr("versés sur votre Wallet (commission de 5 % déduite) ·", "paid to your Wallet (5% commission deducted) ·")} {fcfa(waiting)} {tr("en attente d'utilisation", "waiting to be used")}</p>
                {sold.length > 0 && <p className="text-navy/70">{Object.keys(TP_KIND_LABELS).map((k) => [k, sold.filter((p) => p.kind === k).length] as const).filter(([, n]) => n > 0).map(([k, n]) => `${tx(TP_KIND_LABELS[k])} : ${n}`).join(" · ")}</p>}
              </section>

              {lines.length > 0 && <h2 className="font-bold">{tr("Mes lignes (", "My lines (")}{lines.length})</h2>}
              {lines.map((l) => (
                <section key={l.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
                  <p className="font-bold">{tx(TP_MODE_LABELS[l.mode])} {l.code} <span className="text-sm font-normal">· {tx(TP_LINE_STATUS_LABELS[l.status])}{l.status === "publiee" ? (l.official ? tr(", officielle", ", official") : tr(", communautaire", ", community")) : ""}{!l.active ? tr(" · hors service", " · out of service") : ""}</span></p>
                  <p className="text-sm text-navy/70">{((l.tp_stops ?? []) as Stop[]).slice().sort((a, b) => a.seq - b.seq).map((s) => `${s.name} (${s.offset_min} min)`).join(" → ")}</p>
                  {l.reason && <p className="text-sm text-red-700">{tr("Motif :", "Reason:")} {l.reason}{tr(". Corrigez puis renvoyez la ligne ci-dessous avec le même numéro.", ". Correct it, then send the line again below with the same number.")}</p>}
                  {l.status !== "refusee" && (
                    <form action={updateLine} className="flex flex-wrap items-end gap-3 text-sm">
                      <input type="hidden" name="line" value={l.id} />
                      <label>{tr("Premier départ", "First departure")}<input name="first" type="time" required defaultValue={String(l.first_time).slice(0, 5)} className={`${field} mt-1 block`} /></label>
                      <label>{tr("Dernier départ", "Last departure")}<input name="last" type="time" required defaultValue={String(l.last_time).slice(0, 5)} className={`${field} mt-1 block`} /></label>
                      <label>{tr("Toutes les (min)", "Every (min)")}<input name="freq" type="number" required min={2} max={180} defaultValue={l.frequency_min} className={`${field} mt-1 block w-24`} /></label>
                      <label>Ticket (FCFA)<input name="fare" type="number" required min={50} max={20000} defaultValue={l.fare_fcfa} className={`${field} mt-1 block w-28`} /></label>
                      <label className="py-1"><input name="weekend" type="checkbox" defaultChecked={l.weekend} className="me-1" />{tr("Week-end", "Weekend")}</label>
                      <label className="py-1"><input name="active" type="checkbox" defaultChecked={l.active} className="me-1" />{tr("En service", "In service")}</label>
                      <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
                    </form>
                  )}
                  {((l.tp_alerts ?? []) as { id: string; disruption: boolean; message: string }[]).map((a) => (
                    <form key={a.id} action={liftAlert} className="flex flex-wrap items-center justify-between gap-2 rounded bg-amber/20 p-2 text-sm">
                      <input type="hidden" name="alert" value={a.id} /><span>{a.disruption ? tr("Perturbation", "Disruption") : "Information"} : {a.message}</span>
                      <button className="rounded border border-navy px-2 py-1 font-bold" type="submit">{tr("Lever l'alerte", "Clear the alert")}</button>
                    </form>
                  ))}
                  {l.status === "publiee" && (
                    <form action={publishAlert} className="flex flex-wrap gap-2 text-sm">
                      <input type="hidden" name="line" value={l.id} />
                      <select name="level" aria-label={tr("Type d'alerte", "Type of alert")} className={field}><option value="perturbation">{tr("Perturbation", "Disruption")}</option><option value="information">Information</option></select>
                      <input name="message" required minLength={5} maxLength={300} placeholder={tr("Message aux voyageurs", "Message to passengers")} aria-label={tr("Message aux voyageurs", "Message to passengers")} className={`${field} min-w-0 flex-1 basis-52`} />
                      <button className="rounded border border-navy px-3 py-1 font-bold" type="submit">{tr("Publier l'alerte", "Publish the alert")}</button>
                    </form>
                  )}
                </section>
              ))}

              <form action={submitLine} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
                <h2 className="font-bold">{tr("Ajouter une ligne", "Add a line")}</h2>
                <div className="flex flex-wrap items-end gap-3 text-sm">
                  <label>{tr("Numéro", "Number")}<input name="code" required maxLength={12} className={`${field} mt-1 block w-24`} /></label>
                  <label>{tr("Type", "Type")}<select name="mode" className={`${field} mt-1 block`}>{Object.entries(TP_MODE_LABELS).map(([k, v]) => <option key={k} value={k}>{tx(v)}</option>)}</select></label>
                  <label>{tr("Premier départ", "First departure")}<input name="first" type="time" required defaultValue="05:30" className={`${field} mt-1 block`} /></label>
                  <label>{tr("Dernier départ", "Last departure")}<input name="last" type="time" required defaultValue="21:00" className={`${field} mt-1 block`} /></label>
                  <label>{tr("Toutes les (min)", "Every (min)")}<input name="freq" type="number" required min={2} max={180} className={`${field} mt-1 block w-24`} /></label>
                  <label>Ticket (FCFA)<input name="fare" type="number" required min={50} max={20000} className={`${field} mt-1 block w-28`} /></label>
                  <label className="py-1"><input name="weekend" type="checkbox" defaultChecked className="me-1" />{tr("Circule le week-end", "Runs at weekends")}</label>
                </div>
                <p className="text-sm">{tr("Arrêts dans l'ordre, avec le temps de trajet depuis le premier (0 pour le premier). Laissez vides les lignes inutiles. Le retour suit le même parcours.", "Stops in order, with the travel time from the first one (0 for the first). Leave unused rows empty. The return trip follows the same route.")}</p>
                <div className="space-y-2">
                  {Array.from({ length: 12 }, (_, i) => (
                    <div key={i} className="flex gap-2 text-sm">
                      <input name="stop_name" required={i < 2} placeholder={`${tr("Arrêt", "Stop")} ${i + 1}`} aria-label={`${tr("Nom de l'arrêt", "Stop name")} ${i + 1}`} className={`${field} min-w-0 flex-1 basis-52`} />
                      <select name="stop_zone" aria-label={`${tr("Quartier de l'arrêt", "Stop area")} ${i + 1}`} className={field}>{VTC_ZONES.map((z) => <option key={z}>{z}</option>)}</select>
                      <input name="stop_min" type="number" min={0} max={300} required={i < 2} defaultValue={i === 0 ? 0 : undefined} placeholder="min" aria-label={`${tr("Minutes depuis le départ, arrêt", "Minutes from the start, stop")} ${i + 1}`} className={`${field} w-20`} />
                    </div>
                  ))}
                </div>
                <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Envoyer à la validation", "Send for approval")}</button>
              </form>

              <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
                <h2 className="text-base font-bold">{tr("Contrôleurs", "Inspectors")}</h2>
                {(controllers ?? []).map((c) => (
                  <form key={c.profile_id} action={removeController} className="flex items-center justify-between gap-2"><input type="hidden" name="profile" value={c.profile_id} /><span>{c.full_name}</span><button className="rounded border border-red-600 px-2 py-1 font-bold text-red-700" type="submit">{tr("Retirer", "Remove")}</button></form>
                ))}
                <form action={addController} className="flex flex-wrap gap-2">
                  <input name="email" type="email" required placeholder={tr("E-mail du compte Transvia", "E-mail of the Transvia account")} aria-label={tr("E-mail du contrôleur", "Inspector's e-mail")} className={`${field} min-w-0 flex-1 basis-52`} />
                  <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{tr("Ajouter", "Add")}</button>
                </form>
              </section>
            </>
          )}
        </>
      )}
    </div>
  );
}
