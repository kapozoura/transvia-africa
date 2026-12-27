import { getTr } from "@/lib/langue";
import type { Place } from "@/lib/pays";

// Villes d'un menu déroulant, rangées par pays dès qu'il y en a plusieurs.
export default function CityOptions({ places }: { places: Place[] }) {
  const { tx } = getTr();
  if (places.length === 1) return <>{places[0].cities.map((c) => <option key={c}>{c}</option>)}</>;
  return <>{places.map((p) => <optgroup key={p.code} label={tx(p.country)}>{p.cities.map((c) => <option key={c}>{c}</option>)}</optgroup>)}</>;
}
