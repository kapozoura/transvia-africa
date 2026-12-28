import type { Metadata } from "next";
import Link from "next/link";
import TripRow from "@/components/TripRow";
import { getT } from "@/lib/i18n";
import { createClient } from "@/lib/supabase/server";
import type { MyTrip } from "@/lib/voyages";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Mes voyages — Transvia Africa" };

export default async function MyTripsPage() {
  const t = getT();
  const { data, error } = await createClient().rpc("vis_my");
  const all = (data ?? []) as MyTrip[];
  const open = all.filter((x) => x.state === "en_cours"), past = all.filter((x) => x.state !== "en_cours");
  return (
    <div className="space-y-4">
      <h1 className="text-2xl font-extrabold">{t("Mes voyages", "My trips")}</h1>
      {error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{t("La liste n'a pas pu être chargée : rechargez la page.", "The list could not be loaded: please reload the page.")}</p>}
      <h2 className="font-bold">{t("En cours et à venir", "Current and upcoming")}</h2>
      {!error && open.length === 0 && <p className="text-sm">{t("Rien de prévu pour le moment.", "Nothing planned right now.")} <Link href="/recherche" className="font-semibold underline">{t("Chercher un trajet", "Find a trip")}</Link></p>}
      <p className="text-sm"><Link href="/prevenez-moi" className="font-semibold underline">{t("Être prévenu d'un nouveau départ", "Get told about new departures")}</Link></p>
      {open.map((x) => <TripRow key={x.service + x.id} x={x} />)}
      {past.length > 0 && <h2 className="pt-2 font-bold">{t("Passés", "Past")}</h2>}
      {past.map((x) => <TripRow key={x.service + x.id} x={x} />)}
    </div>
  );
}
