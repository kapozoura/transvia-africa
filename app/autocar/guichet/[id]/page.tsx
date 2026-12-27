import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import PrintButton from "@/components/PrintButton";
import QrCode from "@/components/QrCode";
import StationNav from "@/components/StationNav";
import { siteOrigin } from "@/lib/bus";
import { getTr } from "@/lib/langue";
import { BUS_BOOKING_LABELS } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { addBags, cancelDesk } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Billet au guichet — Transvia Africa", referrer: "no-referrer" };
type T = {
  id: string; ref: string; channel: string; status: string; cash: number; extra: number; sold_at: string; agent: string | null; company: string; phone: string | null; origin: string; destination: string; departs_at: string; arrives_at: string; delay: number; quay: string | null; departure_status: string; plate: string;
  seats: { seat: number; name: string; phone: string | null; code: string; boarded: boolean }[] | null; bags: { code: string; loaded: boolean; returned: boolean }[];
};

export default async function DeskTicketPage({ params, searchParams }: { params: { id: string }; searchParams: { imprimer?: string; ok?: string; error?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const t = (await createClient().rpc("bus_desk_ticket", { p_booking: params.id })).data as T | null;
  if (!t) notFound();
  const origin = siteOrigin(), seats = t.seats ?? [], path = `/autocar/guichet/${t.id}`;
  const live = ["confirme", "embarque"].includes(t.status), before = live && t.departure_status === "programme";
  const free = Math.max(seats.length + t.extra - t.bags.length, 0), more = Math.max(4 - t.extra, 0);
  const labels = searchParams.imprimer === "bagages" && t.bags.length > 0;
  const paper = "flex flex-col items-center gap-2 rounded-xl border-2 border-navy bg-white p-4 text-center [break-inside:avoid]";

  if (labels) return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-4 print:hidden"><PrintButton label={tr("Imprimer les étiquettes", "Print the labels")} /><Link href={path} className="font-semibold underline">{tr("Retour au billet", "Back to the ticket")} {t.ref}</Link></div>
      <div className="grid gap-4 sm:grid-cols-2 print:grid-cols-2">{t.bags.map((g, i) => (
        <section key={g.code} className={paper}>
          <p className="text-xl font-extrabold">{t.origin} → {t.destination}</p>
          <QrCode text={`${origin}/autocar/bagages?c=${g.code}`} label={`${tr("Étiquette du bagage", "Bag label")} ${g.code}`} />
          <p className="text-xl font-extrabold tracking-widest">{g.code}</p>
          <p className="font-bold">{seats[0]?.name}</p>
          <p className="text-sm">{t.company} · {fmtDate(t.departs_at)} · {t.ref} · {i + 1}/{t.bags.length}</p>
        </section>))}</div>
    </div>
  );

  return (
    <div className="space-y-4">
      <StationNav title={`${tr("Billet", "Ticket")} ${t.ref}`} current="" ok={searchParams.ok} error={searchParams.error} />
      <section className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
        <p className="text-xl font-extrabold">{t.origin} → {t.destination}</p>
        <p className="font-semibold">{fmtDate(t.departs_at)}{t.delay > 0 ? ` (+${t.delay} min)` : ""}{t.quay ? ` · ${tr("Quai", "Platform")} ${t.quay}` : ""}</p>
        <p>{t.company}{t.phone ? ` · ${t.phone}` : ""} · {t.plate} · {t.ref} · <b>{tx(BUS_BOOKING_LABELS[t.status])}</b></p>
        <p>{t.channel === "guichet" ? <>{tr("Vendu au guichet par", "Sold at the desk by")} {t.agent}, {fmtDate(t.sold_at)} · </> : <>{tr("Acheté en ligne", "Bought online")}{t.cash > 0 ? " · " : ""}</>}{(t.cash > 0 || (t.channel === "guichet" && live)) && <b>{tr("Reçu en espèces :", "Received in cash:")} {fcfa(t.cash)}</b>}</p>
        <p className="hidden text-xs print:block">{tr("Version de test : aucun paiement réel. Ce reçu n'est pas une facture fiscale.", "Test version: no real payment. This receipt is not a tax invoice.")}</p>
      </section>
      {live && (
        <>
          <PrintButton label={tr("Imprimer les billets", "Print the tickets")} />
          <div className="grid gap-4 sm:grid-cols-2">{seats.map((s) => (
            <section key={s.code} className={paper}>
              <p className="text-lg font-extrabold">{tr("Siège", "Seat")} {s.seat}</p><p className="font-semibold">{s.name}</p>
              {s.boarded ? <p className="rounded bg-green-50 p-4 font-bold text-green-700">{tr("Embarqué", "Boarded")}</p> : <QrCode text={`${origin}/autocar/controle?b=${s.code}`} label={`${tr("QR code du billet de", "QR code of the ticket of")} ${s.name}${tr(", siège", ", seat")} ${s.seat}`} />}
              <p className="text-xs">{t.origin} → {t.destination} · {fmtDate(t.departs_at)} · {t.ref}</p>
            </section>))}</div>
        </>
      )}
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm print:hidden">
        <h2 className="text-base font-bold">{tr("Bagages en soute", "Bags in the hold")} ({t.bags.length})</h2>
        {t.bags.map((g) => <p key={g.code} className="flex flex-wrap justify-between gap-2 border-t pt-2"><Link href={`/autocar/bagages?c=${g.code}`} className="font-bold underline">{g.code}</Link><span>{g.returned ? tr("Rendu", "Handed back") : g.loaded ? tr("En soute", "In the hold") : tr("Enregistré, pas encore en soute", "Checked in, not in the hold yet")}</span></p>)}
        {t.bags.length > 0 && <Link href={`${path}?imprimer=bagages`} className="inline-block rounded border px-3 py-2 font-bold">{tr("Étiquettes à imprimer", "Labels to print")}</Link>}
        {before && free > 0 && <form action={addBags} className="flex flex-wrap items-center gap-2 border-t pt-3"><input type="hidden" name="booking" value={t.id} /><label>{tr("Bagages compris dans le billet", "Bags included in the ticket")} <select name="count" className="rounded border px-2 py-2">{Array.from({ length: free }, (_, i) => <option key={i} value={i + 1}>{i + 1}</option>)}</select></label><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button></form>}
        {before && free === 0 && more > 0 && <form action={addBags} className="flex flex-wrap items-center gap-2 border-t pt-3"><input type="hidden" name="booking" value={t.id} /><input type="hidden" name="cash" value="oui" /><label>{tr("Bagages en plus", "Extra bags")} <select name="count" className="rounded border px-2 py-2">{Array.from({ length: more }, (_, i) => <option key={i} value={i + 1}>{i + 1} · {fcfa((i + 1) * 2000)}</option>)}</select></label><button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">{tr("Espèces reçues : enregistrer", "Cash received: check in")}</button></form>}
      </section>
      {before && t.status === "confirme" && t.channel === "guichet" && (
        <details className="rounded-xl bg-white p-4 text-sm shadow-sm print:hidden">
          <summary className="cursor-pointer font-semibold text-red-700">{tr("Annuler ce billet", "Cancel this ticket")}</summary>
          <form action={cancelDesk} className="mt-2 space-y-2 rounded bg-red-50 p-3"><input type="hidden" name="booking" value={t.id} /><p>{tr("Vous rendrez en espèces :", "You will give back in cash:")} <b>{fcfa(t.cash)}</b>. {tr("C'est définitif.", "This cannot be undone.")}</p><button className="rounded bg-red-600 px-3 py-2 font-bold text-white" type="submit">{tr("Confirmer l'annulation", "Confirm the cancellation")}</button></form>
        </details>
      )}
    </div>
  );
}
