"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

function done(path: string, key: "ok" | "error", msg: string): never {
  redirect(`${path}?${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();

export async function createMission(formData: FormData) {
  const { error } = await createClient().rpc("fret_create", {
    p_origin: str(formData, "origin"), p_destination: str(formData, "destination"),
    p_pickup_address: str(formData, "pickup_address"), p_delivery_address: str(formData, "delivery_address"),
    p_pickup_date: str(formData, "pickup_date"), p_cargo: str(formData, "cargo"), p_truck_type: str(formData, "truck_type"),
    p_description: str(formData, "description"), p_weight: Number(formData.get("weight")), p_volume: Number(str(formData, "volume").replace(",", ".")),
    p_recipient_name: str(formData, "recipient_name"), p_recipient_phone: str(formData, "recipient_phone"),
  });
  revalidatePath("/fret");
  if (error) done("/fret", "error", frError(error));
  done("/fret", "ok", "Demande publiée et payée par votre Wallet (séquestre). Donnez le code de livraison à votre destinataire.");
}
export async function cancelMission(formData: FormData) {
  const { data, error } = await createClient().rpc("fret_cancel", { p_mission: str(formData, "mission") });
  revalidatePath("/fret");
  if (error) done("/fret", "error", frError(error));
  done("/fret", "ok", `Mission annulée. Remboursement : ${data} FCFA.`);
}

// ---- Chauffeur ----
export async function addTruck(formData: FormData) {
  const { error } = await createClient().rpc("fret_add_truck", {
    p_plate: str(formData, "plate"), p_model: str(formData, "model"), p_type: str(formData, "truck_type"),
    p_volume: Number(str(formData, "volume").replace(",", ".")), p_payload: Number(formData.get("payload")),
  });
  revalidatePath("/fret/chauffeur");
  if (error) done("/fret/chauffeur", "error", frError(error));
  done("/fret/chauffeur", "ok", "Camion ajouté. Ajoutez maintenant ses papiers : Transvia ne peut pas l'approuver sans eux.");
}
export async function acceptMission(formData: FormData) {
  const { error } = await createClient().rpc("fret_accept", { p_mission: str(formData, "mission"), p_truck: str(formData, "truck") });
  revalidatePath("/fret/chauffeur");
  if (error) done("/fret/chauffeur", "error", frError(error));
  done("/fret/chauffeur", "ok", "Mission acceptée.");
}
export async function driverCancel(formData: FormData) {
  const { error } = await createClient().rpc("fret_driver_cancel", { p_mission: str(formData, "mission") });
  revalidatePath("/fret/chauffeur");
  if (error) done("/fret/chauffeur", "error", frError(error));
  done("/fret/chauffeur", "ok", "Vous vous êtes désisté : la mission retourne dans la liste.");
}
export async function startMission(formData: FormData) {
  const { error } = await createClient().rpc("fret_start", { p_mission: str(formData, "mission"), p_measured_kg: Number(formData.get("measured")) });
  revalidatePath("/fret/chauffeur");
  if (error) done("/fret/chauffeur", "error", frError(error));
  done("/fret/chauffeur", "ok", "Marchandise enlevée : bonne route.");
}
export async function deliverMission(formData: FormData) {
  const { data, error } = await createClient().rpc("fret_deliver", { p_mission: str(formData, "mission"), p_otp: str(formData, "otp") });
  revalidatePath("/fret/chauffeur");
  if (error) done("/fret/chauffeur", "error", frError(error));
  done("/fret/chauffeur", "ok", `Livraison confirmée. ${data} FCFA crédités sur votre Wallet (commission Transvia de 8 % déduite).`);
}
