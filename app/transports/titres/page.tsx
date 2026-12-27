import { getTr } from "@/lib/langue";
import Link from "next/link";
import KeepOffline from "@/components/KeepOffline";
import PayBy from "@/components/PayBy";
import QrCode from "@/components/QrCode";
import { siteOrigin } from "@/lib/bus";
import { createClient } from "@/lib/supabase/server";
import { TP_KIND_LABELS, TP_MODE_LABELS, TP_PASS_STATUS_LABELS, dayPlus, fcfa } from "@/lib/roles";
import { buyPass, refundPass } from "../actions";

export const dynamic = "force-dynamic";

type Line = { id: string; code: string; mode: string; fare_fcfa: number; operator_id: string; status: string; active: boolean };
type Op = { profile_id: string; name: string; day_fcfa: number | null; week_fcfa: number | null; month_fcfa: number | null };

export default async function TitresPage({ searchParams }: { searchParams: { line?: string; ok?: string; error?: string } }) {
  const { en, tr, tx, fmtDay } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("tp_sweep");
  const [{ data: l }, { data: o }, { data: mine }, { data: codes }] = await Promise.all([
    supabase.from("tp_lines").select("id, code, mode, fare_fcfa, operator_id, status, active").order("code"),
    supabase.from("tp_operators").select("profile_id, name, day_fcfa, week_fcfa, month_fcfa").order("name"),
    supabase.from("tp_passes").select("id, operator_id, line_id, kind, price_fcfa, valid_from, valid_until, status").eq("holder_id", user!.id).order("created_at", { ascending: false }).limit(30),
    supabase.rpc("tp_my_codes"),
  ]);
  const lines = (l ?? []) as Line[];
  const ops = (o ?? []) as Op[];
  const onSale = lines.filter((x) => x.status === "publiee" && x.active);
  const opName = (id: string) => ops.find((x) => x.profile_id === id)?.name ?? "";
  const code = new Map(((codes ?? []) as { pass_id: string; code: string }[]).map((c) => [c.pass_id, c.code]));
  const chosen = onSale.find((x) => x.id === searchParams.line);
  const origin = siteOrigin();
  const today = dayPlus(0);
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-2xl font-extrabold">{tr("Mes titres de transport", "My transport tickets")}</h1>
        <Link href="/transports" className="text-sm font-semibold underline">{tr("Horaires et itinéraires", "Timetables and routes")}</Link>
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}

      {code.size > 0 && <KeepOffline en={en} title={tr("Mes titres de transport", "My transport tickets")} />}
      {(mine ?? []).length === 0 && <p className="text-sm text-navy/60">{tr("Vous n'avez pas encore de titre.", "You have no ticket yet.")}</p>}
      {(mine ?? []).map((p) => {
        const c = code.get(p.id);
        const line = lines.find((x) => x.id === p.line_id);
        return (
          <section key={p.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <p className="font-bold">{tx(TP_KIND_LABELS[p.kind])}{line ? ` ${tr("· ligne", "· line")} ${line.code}` : ""} <span className="text-sm font-normal">· {opName(p.operator_id)} · {fcfa(p.price_fcfa)}</span></p>
            <p className="text-sm">{tx(TP_PASS_STATUS_LABELS[p.status])}{p.status === "valide" ? (p.kind === "ticket" ? ` ${tr("jusqu'au", "until")} ${fmtDay(p.valid_until)}` : ` ${tr("du", "from")} ${fmtDay(p.valid_from)} ${tr("au", "to")} ${fmtDay(p.valid_until)}`) : ""}</p>
            {c && <QrCode text={`${origin}/transports/controle?c=${c}`} label={tr("QR code du titre", "Ticket QR code")} />}
            {c && <p className="rounded bg-amber/20 p-2 text-sm">{tr("Montrez le QR code au contrôleur, ou donnez ce code :", "Show the QR code to the inspector, or give this code:")} <b className="block text-2xl tracking-widest">{c.slice(0, 4)} {c.slice(4)}</b></p>}
            {p.status === "valide" && (p.kind === "ticket" || p.valid_from > today) && (
              <form action={refundPass}><input type="hidden" name="pass" value={p.id} /><button className="rounded border px-3 py-1 text-sm font-bold" type="submit">{tr("Me faire rembourser", "Get a refund")}</button></form>
            )}
          </section>
        );
      })}

      <h2 className="font-bold">{tr("Acheter un titre", "Buy a ticket")}</h2>
      {onSale.length === 0 && <p className="text-sm text-navy/60">{tr("Aucune ligne en vente pour le moment.", "No line on sale for now.")}</p>}
      {(chosen ? [chosen] : onSale).map((x) => (
        <form key={x.id} action={buyPass} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
          <input type="hidden" name="kind" value="ticket" /><input type="hidden" name="target" value={x.id} /><input type="hidden" name="expected" value={x.fare_fcfa} />
          <p className="text-sm"><b>{tr("Ticket ligne", "Ticket, line")} {x.code}</b> · {tx(TP_MODE_LABELS[x.mode])} · {opName(x.operator_id)}<br />{tr("Un trajet, valable 30 jours, remboursable tant qu'il n'est pas utilisé", "One trip, valid 30 days, refundable while unused")}</p>
<PayBy service="transports" />
          <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Payer", "Pay")} {fcfa(x.fare_fcfa)}</button>
        </form>
      ))}
      {chosen && onSale.length > 1 && <Link href="/transports/titres" className="text-sm font-semibold underline">{tr("Voir toutes les lignes", "See all lines")}</Link>}
      {ops.filter((x) => onSale.some((y) => y.operator_id === x.profile_id) && (!chosen || chosen.operator_id === x.profile_id)).flatMap((x) =>
        ([["jour", x.day_fcfa], ["semaine", x.week_fcfa], ["mois", x.month_fcfa]] as [string, number | null][]).filter(([, price]) => price !== null).map(([kind, price]) => (
          <form key={x.profile_id + kind} action={buyPass} className="flex flex-wrap items-end justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="kind" value={kind} /><input type="hidden" name="target" value={x.profile_id} /><input type="hidden" name="expected" value={price!} />
            <p className="text-sm"><b>{tx(TP_KIND_LABELS[kind])}</b> {tr("· toutes les lignes", "· all lines of")} {x.name}<br />{tr("Remboursable avant le premier jour", "Refundable before the first day")}</p>
            <label className="text-sm">{tr("Premier jour", "First day")}<input name="start" type="date" required min={today} max={dayPlus(30)} defaultValue={today} className="mt-1 block rounded border px-2 py-1" /></label>
            <PayBy service="transports" />
            <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Payer", "Pay")} {fcfa(price)}</button>
          </form>
        )))}
    </div>
  );
}
