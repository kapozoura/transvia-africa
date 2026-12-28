import RideLive from "@/components/RideLive";
import { VILLES } from "@/lib/carte";
import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import BorderNote from "@/components/BorderNote";
import BusRides from "@/components/BusRides";
import KeepOffline from "@/components/KeepOffline";
import PrintButton from "@/components/PrintButton";
import QrCode from "@/components/QrCode";
import StarPick from "@/components/StarPick";
import { siteOrigin, type BusBooking, type BusTicket } from "@/lib/bus";
import { createClient } from "@/lib/supabase/server";
import { BUS_BOOKING_LABELS } from "@/lib/roles";
import { declareLostBus, rateBus } from "../../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Billet Autocar — Transvia Africa" };

export default async function BilletPage({ params, searchParams }: { params: { id: string }; searchParams: { ok?: string; error?: string; vtc?: string; zone?: string; station?: string } }) {
  const { tr, tx, fmtDate, fcfa } = getTr();
  const supabase = createClient();
  const { data } = await supabase.rpc("bus_my_bookings");
  const b = ((data ?? []) as BusBooking[]).find((x) => x.id === params.id);
  if (!b) notFound();
  const { data: rows } = await supabase.rpc("bus_tickets", { p_booking: b.id });
  const tickets = (rows ?? []) as BusTicket[];
  const { data: mark } = await supabase.rpc("bus_my_rating", { p_booking: b.id });
  const rated = ((mark ?? []) as { stars: number; comment: string; reply: string | null }[])[0];
  const [{ data: place }, { data: lostRows }] = await Promise.all([supabase.from("bus_departures").select("quay, intl").eq("id", b.departure_id).maybeSingle(), supabase.rpc("bus_lost_mine", { p_booking: b.id })]);
  const { data: paid } = await supabase.from("bus_bookings").select("guarantee_fcfa").eq("id", b.id).maybeSingle();
  const bags = ((await supabase.rpc("bus_my_bags", { p_booking: b.id })).data ?? []) as { code: string; loaded: boolean; returned: boolean }[];
  const lost = (lostRows ?? []) as { id: string; description: string; status: string; answer: string | null }[];
  const travelled = ["embarque", "arrive"].includes(b.status) && Date.parse(b.arrives_at) > Date.now() - 30 * 86400000;
  const hasDriver = b.status === "arrive" && !rated && Boolean((await supabase.rpc("bus_has_driver", { p_booking: b.id })).data);
  const usable = ["confirme", "embarque"].includes(b.status);
  const origin = siteOrigin();
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2 print:hidden">
        <Link href="/autocar/billets" className="text-sm font-semibold underline">{tr("Mes billets", "My tickets")}</Link>
        <PrintButton label={usable ? tr("Imprimer ou enregistrer en PDF", "Print or save as PDF") : tr("Imprimer le reçu", "Print the receipt")} />
      </div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700 print:hidden">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      {usable && <KeepOffline title={`${tr("Autocar", "Coach")} ${b.origin} → ${b.destination}, ${fmtDate(b.departs_at)}`} />}
      <section className="space-y-1 rounded-xl bg-white p-4 shadow-sm">
        <h1 className="text-2xl font-extrabold">{b.origin} → {b.destination}</h1>
        <p className="font-semibold">{fmtDate(b.departs_at)}{b.delay_min > 0 ? ` ${tr("(retard annoncé +", "(delay announced +")}${b.delay_min} min)` : ""}</p>
        {usable && place?.quay && <p className="w-fit rounded bg-amber/20 px-3 py-2 text-lg font-extrabold">{tr("Quai", "Platform")} {place.quay}</p>}
        <p className="text-sm">{tr("Arrivée prévue :", "Expected arrival:")} {fmtDate(b.arrives_at)}{tr(". Heure d'Abidjan.", ". Abidjan time.")}</p>
        <p className="text-sm">{b.company}{b.phone ? ` · ${b.phone}` : ""}{b.address ? ` · ${b.address}` : ""}</p>
        <p className="text-sm">{tr("Autocar", "Coach")} {b.vehicle}, {b.plate} {tr("· Référence", "· Reference")} <b>{b.ref}</b> · <b>{tx(BUS_BOOKING_LABELS[b.status])}</b></p>
      </section>
      {b.status === "embarque" && <RideLive kind="autocar" ride={b.departure_id} stage="route" goal={VILLES[b.destination] ?? null} />}
      {usable && (
        <div className="grid gap-4 sm:grid-cols-2">
          {tickets.map((t) => (
            <section key={t.code} className="flex flex-col items-center gap-2 rounded-xl bg-white p-4 text-center shadow-sm [break-inside:avoid]">
              <p className="text-lg font-extrabold">{tr("Siège", "Seat")} {t.seat_no}</p>
              <p className="font-semibold">{t.passenger_name}</p>
              {t.boarded_at ? <p className="rounded bg-green-50 p-4 font-bold text-green-700">{tr("Embarqué le", "Boarded on")} {fmtDate(t.boarded_at)}</p> : <QrCode text={`${origin}/autocar/controle?b=${t.code}`} label={`${tr("QR code du billet de", "QR code of the ticket of")} ${t.passenger_name}${tr(", siège", ", seat")} ${t.seat_no}`} />}
            </section>
          ))}
        </div>
      )}
      {usable && <p className="text-sm text-navy/70 print:hidden">{tr("Montrez un QR code par voyageur à l'embarquement, ouvert 2 h avant le départ. Ne le partagez pas : la première personne qui le présente embarque.", "Show one QR code per traveller when boarding, open 2 h before departure. Do not share it: the first person to show it boards.")}</p>}
      {bags.length > 0 && (
        <section className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
          <h2 className="font-bold">{tr("Vos bagages en soute", "Your bags in the hold")}</h2>
          {bags.map((g) => <p key={g.code} className="flex flex-wrap justify-between gap-2 border-t py-1"><b>{g.code}</b><span>{g.returned ? tr("Rendu", "Handed back") : g.loaded ? tr("En soute", "In the hold") : tr("Enregistré, pas encore en soute", "Checked in, not in the hold yet")}</span></p>)}
          <p className="text-xs text-navy/70">{tr("Gardez ce billet : la référence", "Keep this ticket: the reference")} {b.ref} {tr("est demandée pour vous rendre vos bagages.", "is required to hand your bags back to you.")}</p>
        </section>
      )}
      {usable && place?.intl && <BorderNote />}
      {Boolean(paid?.guarantee_fcfa) && <p className="rounded-xl bg-green-50 p-4 text-sm font-semibold text-green-700">{tr("Correspondance garantie : votre VTC vous a fait rater l'autocar, Transvia vous a rendu", "Guaranteed connection: your ride made you miss the coach, Transvia gave you back")} {fcfa(paid!.guarantee_fcfa)}.</p>}
      <BusRides booking={b.id} query={searchParams} />
      {b.status === "arrive" && (
        <section id="note" className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm print:hidden">
          <h2 className="font-bold">{rated ? tr("Votre note", "Your rating") : tr("Comment s'est passé le voyage ?", "How was the trip?")}</h2>
          {rated ? <><p><b>{rated.stars} ★</b>{rated.comment ? ` · ${rated.comment}` : ""}</p>{rated.reply && <p>{tr("Réponse de la compagnie :", "Company's reply:")} {rated.reply}</p>}</> : (
            <form action={rateBus} className="space-y-2">
              <input type="hidden" name="booking" value={b.id} />
              <p className="font-semibold">{tr("Le voyage", "The trip")}</p>
              <StarPick />
              {hasDriver && <><p className="font-semibold">{tr("La conduite du chauffeur (facultatif)", "The driver's driving (optional)")}</p><StarPick name="driver_stars" required={false} /></>}
              <textarea name="comment" maxLength={300} rows={2} aria-label={tr("Commentaire", "Comment")} placeholder={tr("Commentaire (facultatif), visible sans votre nom", "Comment (optional), shown without your name")} className="w-full rounded border px-3 py-2" />
              <button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{tr("Envoyer ma note", "Send my rating")}</button>
            </form>
          )}
        </section>
      )}
      {(lost.length > 0 || travelled) && (
        <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm print:hidden">
          <h2 className="font-bold">{tr("Objet perdu", "Lost item")}</h2>
          {lost.map((o) => <p key={o.id} className="rounded bg-sand p-2"><b>{o.description}</b> · {o.status === "declare" ? tr("la compagnie cherche", "the company is looking") : o.status === "retrouve" ? tr("retrouvé", "found") : o.status === "rendu" ? tr("rendu", "returned") : tr("pas trouvé", "not found")}{o.answer ? ` : ${o.answer}` : ""}</p>)}
          {travelled && lost.length < 3 && <details><summary className="cursor-pointer font-semibold underline">{tr("Vous avez oublié quelque chose dans l'autocar ?", "Left something on the coach?")}</summary><form action={declareLostBus} className="mt-2 flex flex-wrap gap-2"><input type="hidden" name="booking" value={b.id} /><input name="description" required minLength={5} maxLength={300} aria-label={tr("Description de l'objet", "Description of the item")} placeholder={tr("Décrivez l'objet et l'endroit", "Describe the item and where it was")} className="min-w-0 flex-1 basis-52 rounded border px-3 py-2" /><button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Déclarer", "Report it")}</button></form></details>}
        </section>
      )}
      <section className="rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="font-bold">{tr("Reçu", "Receipt")}</h2>
        <dl className="mt-1 divide-y">
          <div className="flex justify-between py-1"><dt>{tr("Acheté le", "Bought on")}</dt><dd>{fmtDate(b.created_at)}</dd></div>
          <div className="flex justify-between py-1"><dt>{tr("Voyageurs", "Travellers")}</dt><dd>{tickets.length || "—"}</dd></div>
          <div className="flex justify-between py-1"><dt>{tr("Bagages supplémentaires", "Extra bags")}</dt><dd>{b.baggage_extra}</dd></div>
          {b.fees_fcfa > 0 && <div className="flex justify-between py-1"><dt>{tr("Dont frais de modification", "Including change fees")}</dt><dd>{fcfa(b.fees_fcfa)}</dd></div>}
          <div className="flex justify-between py-1 font-bold"><dt>{tr("Payé avec le Wallet", "Paid with the Wallet")}</dt><dd>{fcfa(b.total_fcfa)}</dd></div>
          {b.refunded_fcfa > 0 && <div className="flex justify-between py-1 font-bold"><dt>{tr("Remboursé", "Refunded")}</dt><dd>{fcfa(b.refunded_fcfa)}</dd></div>}
        </dl>
        <p className="mt-2 text-xs text-navy/70">{tr("Version de test : aucun paiement réel. Ce reçu n'est pas une facture fiscale.", "Test version: no real payment. This receipt is not a tax invoice.")}</p>
      </section>
    </div>
  );
}
