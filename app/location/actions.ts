"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { buy } from "@/lib/corp";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";
import { fcfa } from "@/lib/roles";

const RENTER = "/location/mes-locations";
const OWNER = "/location/loueur";

function done(path: string, key: "ok" | "error", msg: string): never {
  revalidatePath("/location", "layout");
  redirect(`${path}${path.includes("?") ? "&" : "?"}${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const num = (f: FormData, k: string) => (str(f, k) === "" ? null : Number(str(f, k)));
// Les actions communes aux deux parties reviennent à l'espace d'où elles sont parties.
const back = (f: FormData) => (str(f, "from") === "loueur" ? OWNER : RENTER);

// ---- Locataire ----
export async function requestRental(formData: FormData) {
  const withDriver = str(formData, "with_driver") === "1";
  const { error, note } = await buy(formData, "location", "rental_request", {
    p_vehicle: str(formData, "vehicle"), p_start: str(formData, "start"), p_end: str(formData, "end"), p_with_driver: withDriver,
    p_license: withDriver ? null : str(formData, "license"), p_license_ok: formData.get("license_ok") === "on", p_expected: num(formData, "expected"),
  });
  if (error) {
    const q = new URLSearchParams({ city: str(formData, "city"), start: str(formData, "start"), end: str(formData, "end"), kind: str(formData, "kind"), driver: withDriver ? "1" : "" });
    done(`/location?${q}`, "error", error);
  }
  done(RENTER, "ok", note ? `Demande envoyée. ${note} Le montant est rendu si le loueur refuse.` : "Demande envoyée. Le montant est en séquestre : il vous est rendu si le loueur refuse ou ne répond pas sous 24 h.");
}
export async function declareReturn(formData: FormData) {
  const { error } = await createClient().rpc("rental_declare_return", { p_booking: str(formData, "booking") });
  if (error) done(RENTER, "error", frError(error));
  done(RENTER, "ok", "Retour déclaré. Le loueur a 48 h pour confirmer ou signaler un problème ; ensuite votre caution est rendue.");
}

// ---- Les deux parties ----
export async function cancelRental(formData: FormData) {
  const { data, error } = await createClient().rpc("rental_cancel", { p_booking: str(formData, "booking") });
  if (error) done(back(formData), "error", frError(error));
  done(back(formData), "ok", `Location annulée. ${fcfa(data as number)} rendus au locataire, caution comprise.`);
}
export async function openDispute(formData: FormData) {
  const { error } = await createClient().rpc("rental_dispute", { p_booking: str(formData, "booking"), p_note: str(formData, "note") });
  if (error) done(back(formData), "error", frError(error));
  done(back(formData), "ok", "Problème signalé. Les fonds sont gelés jusqu'à la décision de l'équipe Transvia.");
}
export async function rateRental(formData: FormData) {
  const { error } = await createClient().rpc("rental_rate", { p_booking: str(formData, "booking"), p_stars: num(formData, "stars") });
  if (error) done(back(formData), "error", frError(error));
  done(back(formData), "ok", "Merci pour votre note.");
}

// ---- Loueur ----
const board = (f: FormData) => { const q = new URLSearchParams(["du", "au"].filter((k) => /^\d{4}-\d{2}-\d{2}$/.test(str(f, k))).map((k) => [k, str(f, k)])); return `/location/loueur/tableau${q.size ? `?${q}` : ""}`; };
export async function blockDates(formData: FormData) {
  const start = str(formData, "start");
  const { error } = await createClient().rpc("rental_block_add", { p_vehicle: str(formData, "vehicle"), p_start: start || null, p_end: str(formData, "end") || start || null, p_note: str(formData, "note") });
  if (error) done(board(formData), "error", frError(error));
  done(board(formData), "ok", "Dates bloquées : personne ne peut réserver ce véhicule pendant cette période.");
}
export async function unblockDates(formData: FormData) {
  const { error } = await createClient().rpc("rental_block_remove", { p_block: str(formData, "block") });
  if (error) done(board(formData), "error", frError(error));
  done(board(formData), "ok", "Dates libérées : le véhicule peut de nouveau être réservé.");
}
export async function retireVehicle(formData: FormData) {
  const { error } = await createClient().rpc("rental_retire_vehicle", { p_vehicle: str(formData, "vehicle") });
  if (error) done(OWNER, "error", frError(error));
  done(OWNER, "ok", "Annonce retirée. Vos anciennes locations restent dans l'historique.");
}
export async function removeRentalPhoto(formData: FormData) {
  const path = str(formData, "from") === "admin" ? "/admin" : OWNER;
  const { error } = await createClient().rpc("rental_photo_remove", { p_photo: str(formData, "photo") });
  if (error) done(path, "error", frError(error));
  done(path, "ok", "Photo retirée.");
}
export async function addRentalVehicle(formData: FormData) {
  const { error } = await createClient().rpc("rental_add_vehicle", {
    p_kind: str(formData, "kind"), p_plate: str(formData, "plate"), p_model: str(formData, "model"), p_city: str(formData, "city"),
    p_area: str(formData, "area"), p_description: str(formData, "description"), p_professional: formData.get("professional") === "on",
    p_price_day: num(formData, "price"), p_deposit: num(formData, "deposit") ?? 0, p_self_drive: formData.get("self_drive") === "on",
    p_driver_fee: formData.get("with_driver") === "on" ? num(formData, "driver_fee") ?? 0 : null,
  });
  if (error) done(OWNER, "error", frError(error));
  done(OWNER, "ok", "Annonce enregistrée. Ajoutez maintenant ses photos et ses papiers : Transvia ne peut pas la publier sans eux.");
}
export async function updateRentalVehicle(formData: FormData) {
  const { error } = await createClient().rpc("rental_update_vehicle", {
    p_vehicle: str(formData, "vehicle"), p_price_day: num(formData, "price"), p_deposit: num(formData, "deposit") ?? 0, p_available: formData.get("available") === "on",
  });
  if (error) done(OWNER, "error", frError(error));
  done(OWNER, "ok", "Annonce mise à jour. Les locations déjà demandées gardent leur prix.");
}
export async function acceptRental(formData: FormData) {
  const { error } = await createClient().rpc("rental_accept", { p_booking: str(formData, "booking") });
  if (error) done(OWNER, "error", frError(error));
  done(OWNER, "ok", "Demande acceptée. Contactez le locataire pour convenir de la remise.");
}
export async function handoverRental(formData: FormData) {
  const { error } = await createClient().rpc("rental_handover", {
    p_booking: str(formData, "booking"), p_code: str(formData, "code"), p_km: num(formData, "km"), p_note: str(formData, "note"),
  });
  if (error) done(OWNER, "error", frError(error));
  done(OWNER, "ok", "Véhicule remis : la location commence.");
}
export async function confirmReturn(formData: FormData) {
  const { data, error } = await createClient().rpc("rental_confirm_return", { p_booking: str(formData, "booking"), p_km: num(formData, "km"), p_note: str(formData, "note") });
  if (error) done(OWNER, "error", frError(error));
  done(OWNER, "ok", `Retour confirmé. ${fcfa(data as number)} crédités sur votre Wallet (commission de 10 % déduite), caution rendue au locataire.`);
}
