"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

function done(key: "ok" | "error", msg: string): never {
  redirect(`/admin?${key}=${encodeURIComponent(msg)}`);
}

export async function decideIdentity(formData: FormData) {
  const decision = String(formData.get("decision"));
  const { error } = await createClient().rpc("decide_identity", {
    p_profile: String(formData.get("profile")),
    p_decision: decision,
    p_reason: String(formData.get("reason") ?? "") || null,
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", decision === "verifie" ? "Identité validée." : "Identité refusée.");
}

export async function decideRole(formData: FormData) {
  const decision = String(formData.get("decision"));
  const { error } = await createClient().rpc("decide_role", {
    p_profile: String(formData.get("profile")),
    p_role: String(formData.get("role")),
    p_decision: decision,
    p_reason: String(formData.get("reason") ?? "") || null,
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision enregistrée.");
}

export async function approveVehicle(formData: FormData) {
  const { error } = await createClient().rpc("bus_approve_vehicle", {
    p_vehicle: String(formData.get("vehicle")), p_approved: formData.get("approve") === "yes",
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision sur le véhicule enregistrée.");
}

export async function approveVtcVehicle(formData: FormData) {
  const { error } = await createClient().rpc("vtc_approve_vehicle", {
    p_vehicle: String(formData.get("vehicle")), p_approved: formData.get("approve") === "yes",
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision sur le véhicule VTC enregistrée.");
}

export async function decideRelay(formData: FormData) {
  const { error } = await createClient().rpc("colis_relay_decide", { p_relay: String(formData.get("relay")), p_ok: formData.get("decision") === "ok", p_reason: String(formData.get("reason") ?? "") });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision sur le point relais enregistrée.");
}

export async function approveCarpoolVehicle(formData: FormData) {
  const { error } = await createClient().rpc("carpool_vehicle_approve", { p_vehicle: String(formData.get("vehicle")), p_ok: true });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Véhicule de covoiturage approuvé.");
}

export async function decideWomen(formData: FormData) {
  const { error } = await createClient().rpc("carpool_women_decide", { p_profile: String(formData.get("profile")), p_ok: formData.get("decision") === "ok" });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision enregistrée.");
}

export async function decideClaim(formData: FormData) {
  const accept = formData.get("decision") === "accept";
  const [fault, person] = String(formData.get("fault") ?? "").split(":");
  const { error } = await createClient().rpc("colis_judge_claim", {
    p_fault: fault, p_profile: person || null, p_charge: formData.get("charge") === "on",
    p_claim: String(formData.get("claim")), p_accept: accept,
    p_amount: accept ? Number(formData.get("amount")) : null, p_note: String(formData.get("note") ?? ""),
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision sur la réclamation enregistrée.");
}

export async function approveTruck(formData: FormData) {
  const { error } = await createClient().rpc("fret_approve_truck", {
    p_truck: String(formData.get("truck")), p_approved: formData.get("approve") === "yes",
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision sur le camion enregistrée.");
}

export async function decideRentalVehicle(formData: FormData) {
  const { error } = await createClient().rpc("rental_decide_vehicle", {
    p_vehicle: String(formData.get("vehicle")), p_accept: formData.get("decision") === "accept", p_reason: String(formData.get("reason") ?? "") || null,
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision sur l'annonce de location enregistrée.");
}

export async function decideRentalDispute(formData: FormData) {
  const { error } = await createClient().rpc("rental_decide_dispute", {
    p_booking: String(formData.get("booking")), p_rental_refund: Number(formData.get("refund")),
    p_deposit_kept: Number(formData.get("kept")), p_note: String(formData.get("note") ?? ""),
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Litige de location tranché : les fonds ont été répartis.");
}

export async function decideTransportLine(formData: FormData) {
  const decision = String(formData.get("decision"));
  const { error } = await createClient().rpc("tp_decide_line", {
    p_line: String(formData.get("line")), p_accept: decision !== "reject", p_official: decision === "official", p_reason: String(formData.get("reason") ?? "") || null,
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision sur la ligne de transport enregistrée.");
}

export async function decideDocument(formData: FormData) {
  const { error } = await createClient().rpc("doc_decide", {
    p_id: String(formData.get("document")), p_accept: formData.get("decision") === "accept", p_reason: String(formData.get("reason") ?? "") || null,
  });
  revalidatePath("/admin");
  if (error) done("error", frError(error));
  done("ok", "Décision sur le document enregistrée.");
}

async function service(fn: string, args: Record<string, unknown>, msg: string) {
  const { error } = await createClient().rpc(fn, args);
  revalidatePath("/", "layout");
  redirect(`/admin/services?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : msg)}`);
}
export async function closeService(f: FormData) {
  const until = String(f.get("until") ?? "");
  await service("svc_close", { p_service: String(f.get("service")), p_reason: String(f.get("reason") ?? ""), p_until: until ? `${until}:00Z` : null }, "Service suspendu. Les professionnels sont prévenus et le motif est affiché aux clients.");
}
export async function openService(f: FormData) { await service("svc_open", { p_service: String(f.get("service")) }, "Service rouvert."); }
