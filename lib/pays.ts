import { CITIES } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export type Place = { code: string; country: string; cities: string[]; numbers: Record<string, string> };
// Pays ouverts et leurs villes. Si la base ne répond pas, la Côte d'Ivoire reste proposée.
const HOME: Place = { code: "CI", country: "Côte d'Ivoire", cities: CITIES, numbers: { police: "110", pompiers: "180", medical: "185" } };
export async function getPlaces(): Promise<Place[]> {
  const { data } = await createClient().rpc("vis_places");
  const list = (data ?? []) as Place[];
  return list.length > 0 ? list : [HOME];
}
export const cityNames = (places: Place[]) => places.flatMap((p) => p.cities);
export const EMERGENCY_LABELS: Record<string, string> = { urgences: "Urgences", police: "Police", gendarmerie: "Gendarmerie", pompiers: "Pompiers", medical: "Ambulance" };
