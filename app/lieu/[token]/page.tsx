import type { Metadata } from "next";
import RideLive from "@/components/RideLive";
import SpotPick from "@/components/SpotPick";
import { getTr } from "@/lib/langue";
import { createClient } from "@/lib/supabase/server";
import { savePlace } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Lieu de livraison — Transvia Africa", robots: { index: false, follow: false }, referrer: "no-referrer" };
type Data = { ref: string; sender: string; recipient: string; city: string; zone: string; address: string; slot_at: string | null; lat: number | null; lon: number | null; note: string };

// Page ouverte par le destinataire, sans compte, avec le lien reçu de l'expéditeur.
export default async function PlacePage({ params, searchParams }: { params: { token: string }; searchParams: { ok?: string; error?: string } }) {
  const { tr, tx, fmtSlot } = getTr();
  const { data } = await createClient().rpc("point_link_get", { p_token: params.token });
  const x = ((data ?? []) as Data[])[0];
  const title = <h1 className="text-2xl font-extrabold">{tr("Où livrer votre colis ?", "Where should we deliver your parcel?")}</h1>;
  if (!x) return <div className="mx-auto max-w-xl space-y-3">{title}<p className="rounded-xl bg-white p-4 shadow-sm">{tr("Ce lien n'est plus valable : le colis est livré, annulé, ou à retirer en gare.", "This link is no longer valid: the parcel is delivered, cancelled, or to be collected at the station.")}</p></div>;
  const known = x.lat !== null || x.note !== "";
  return (
    <div className="mx-auto max-w-xl space-y-4">
      {title}
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
        <p className="text-base font-bold">{x.ref} · {x.city}</p>
        <p>{tr("Envoyé par", "Sent by")} <b>{x.sender}</b> · {tr("Destinataire :", "Recipient:")} <b>{x.recipient}</b></p>
        <p>{tr("Adresse donnée par l'expéditeur :", "Address given by the sender:")} <b>{x.zone}, {x.address}</b></p>
        {x.slot_at && <p>{tr("Créneau :", "Time slot:")} <b>{fmtSlot(x.slot_at)}</b></p>}
        <p className="text-xs text-navy/70">{tr("Adresse ou créneau faux ? Prévenez l'expéditeur : lui seul peut les changer.", "Wrong address or time slot? Tell the sender: only they can change it.")}</p>
      </section>
      <RideLive kind="colis" token={params.token} stage="approche" goal={x.lat !== null && x.lon !== null ? { lat: x.lat, lon: x.lon } : null} />
      <form action={savePlace} className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <input type="hidden" name="token" value={params.token} />
        <SpotPick key={`${x.lat}${x.note}`} side="depart" zone={x.zone} city={x.city} mine asks spot={x.lat !== null && x.lon !== null ? { lat: x.lat, lon: x.lon } : null} note={x.note} title={tr("Montrez votre porte au coursier", "Show the courier your door")} />
        <button className="w-full rounded bg-amber px-4 py-3 font-bold text-navy" type="submit">{known ? tr("Enregistrer le changement", "Save the change") : tr("Enregistrer le lieu", "Save the place")}</button>
        <p className="text-xs text-navy/70">{tr("Seuls l'expéditeur et le coursier voient ce lieu. Il est effacé après la livraison. Transvia ne demande jamais de paiement ni de code sur cette page.", "Only the sender and the courier see this place. It is deleted after delivery. Transvia never asks for a payment or a code on this page.")}</p>
      </form>
    </div>
  );
}
