import type { Metadata } from "next";
import PickupPass from "@/components/PickupPass";
import { getTr } from "@/lib/langue";

export const metadata: Metadata = { title: "Retirer un colis — Transvia Africa", robots: { index: false } };

export default function RetraitPage() {
  const { tr } = getTr();
  return (
    <div className="mx-auto max-w-md space-y-4">
      <h1 className="text-2xl font-extrabold">{tr("Votre colis", "Your parcel")}</h1>
      <PickupPass />
    </div>
  );
}
