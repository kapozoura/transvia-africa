import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import CarpoolNav from "@/components/CarpoolNav";
import TicketScanner from "@/components/TicketScanner";
import { boardPassenger } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Prise en charge — Transvia Africa", referrer: "no-referrer" };

// Ouverte par le QR code du passager, avec l'appareil photo du conducteur.
export default function BoardPage({ searchParams }: { searchParams: { b?: string; c?: string; ok?: string; error?: string } }) {
  const { en, tr } = getTr();
  const ready = /^[0-9a-f-]{36}$/.test(searchParams.b ?? "") && /^\d{6}$/.test(searchParams.c ?? "");
  return (
    <div className="mx-auto max-w-xl space-y-4">
      <h1 className="text-2xl font-extrabold">{tr("Prise en charge", "Passenger pick-up")}</h1>
      <CarpoolNav current="" ok={searchParams.ok} error={searchParams.error} />
      {ready && (
        <form action={boardPassenger} className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
          <input type="hidden" name="from" value="scan" /><input type="hidden" name="booking" value={searchParams.b} /><input type="hidden" name="code" value={searchParams.c} />
          <p>{tr("Le passager est installé dans votre véhicule ?", "Is the passenger in your vehicle?")}</p>
          <button className="w-full rounded bg-green-600 px-4 py-3 text-lg font-bold text-white" type="submit">{tr("Confirmer la montée", "Confirm boarding")}</button>
        </form>
      )}
      <TicketScanner en={en} kind="covoiturage" />
      <p className="text-sm">{tr("Sans caméra, saisissez le code à 6 chiffres du passager dans Conducteur.", "Without a camera, enter the passenger's 6-digit code in Driver.")}</p>
    </div>
  );
}
