"use server";

import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const go = (path: string, key: "ok" | "error", msg: string): never => redirect(`${path}${path.includes("?") ? "&" : "?"}${key}=${encodeURIComponent(msg)}`);
const back = (id: string) => `/autocar/guichet/${encodeURIComponent(id)}`;

export async function sellDesk(f: FormData) {
  const seats = f.getAll("seat").map(Number);
  const { data, error } = await createClient().rpc("bus_desk_sell", { p_departure: str(f, "departure"), p_seats: seats.map((seat, i) => ({ seat, name: str(f, `name_${i + 1}`), phone: str(f, `phone_${i + 1}`) })), p_baggage_extra: Number(f.get("baggage") ?? 0) });
  if (error) go(`/autocar/guichet?d=${encodeURIComponent(str(f, "departure"))}`, "error", frError(error));
  go(back(String(data)), "ok", "Billet vendu : imprimez-le ou montrez le QR code au voyageur.");
}
export async function findDesk(f: FormData) {
  const { data, error } = await createClient().rpc("bus_desk_find", { p_ref: str(f, "ref") });
  if (error || !data) go("/autocar/guichet", "error", error ? frError(error) : "Billet introuvable");
  redirect(back(String(data)));
}
export async function cancelDesk(f: FormData) {
  const id = str(f, "booking");
  const { data, error } = await createClient().rpc("bus_desk_cancel", { p_booking: id });
  if (error) go(back(id), "error", frError(error));
  go(back(id), "ok", `Billet annulé. Rendez ${fcfa(Number(data))} en espèces au voyageur.`);
}
export async function addBags(f: FormData) {
  const id = str(f, "booking");
  const { data, error } = await createClient().rpc("bus_bag_add", { p_booking: id, p_count: Number(f.get("count")), p_cash: f.get("cash") === "oui" });
  if (error) go(back(id), "error", frError(error));
  go(back(id), "ok", Number(data) > 0 ? `Bagages enregistrés. Encaissez ${fcfa(Number(data))} en espèces.` : "Bagages enregistrés : imprimez les étiquettes.");
}
const bag = (code: string) => `/autocar/bagages?c=${encodeURIComponent(code)}`;
export async function loadBag(f: FormData) {
  const { error } = await createClient().rpc("bus_bag_load", { p_code: str(f, "code") });
  go(bag(str(f, "code")), error ? "error" : "ok", error ? frError(error) : "Bagage chargé en soute.");
}
export async function returnBag(f: FormData) {
  // La preuve peut être le lien complet du QR code du billet.
  const proof = str(f, "proof").match(/[?&]b=([0-9A-F]{16})/i)?.[1] ?? str(f, "proof");
  const { error } = await createClient().rpc("bus_bag_return", { p_code: str(f, "code"), p_proof: proof });
  go(bag(str(f, "code")), error ? "error" : "ok", error ? frError(error) : "Bagage rendu à son propriétaire.");
}
