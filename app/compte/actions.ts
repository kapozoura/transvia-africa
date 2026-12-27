"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

function done(path: string, key: "ok" | "error", msg: string): never {
  redirect(`${path}?${key}=${encodeURIComponent(msg)}`);
}

// Toutes les écritures passent par des fonctions SQL qui contrôlent les droits.
export async function submitIdentity(formData: FormData) {
  const { error } = await createClient().rpc("submit_identity", {
    p_doc_type: String(formData.get("doc_type") ?? ""),
    p_doc_number: String(formData.get("doc_number") ?? ""),
  });
  revalidatePath("/compte");
  if (error) done("/compte", "error", frError(error));
  done("/compte", "ok", "Pièce d'identité envoyée : elle sera examinée par l'équipe Transvia.");
}

export async function updateProfile(formData: FormData) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/auth/login");
  const full_name = String(formData.get("full_name") ?? "").trim();
  const phone = String(formData.get("phone") ?? "").trim();
  const city = String(formData.get("city") ?? "").trim();
  const named = formData.has("full_name"); // absent quand l'identité est vérifiée : le nom ne change plus
  if (named && full_name.length < 2) done("/compte", "error", "Nom complet obligatoire.");
  if (phone && !/^\+?[0-9 .-]{8,20}$/.test(phone)) done("/compte", "error", "Numéro de téléphone invalide.");
  const { error } = await supabase.from("profiles").update({ ...(named ? { full_name } : {}), phone: phone || null, city: city || null }).eq("id", user.id);
  revalidatePath("/compte");
  if (error) done("/compte", "error", frError(error));
  done("/compte", "ok", "Vos informations sont à jour.");
}

export async function setPromo(formData: FormData) {
  const ok = formData.get("promo") === "oui";
  const { error } = await createClient().rpc("growth_promo", { p_ok: ok });
  revalidatePath("/compte");
  if (error) done("/compte", "error", frError(error));
  done("/compte", "ok", ok ? "Vous recevrez les offres Transvia." : "Vous ne recevrez plus d'offres. Les messages sur vos trajets et vos achats continuent.");
}

export async function requestRole(formData: FormData) {
  const role = String(formData.get("role") ?? "");
  const { error } = await createClient().rpc("request_role", { p_role: role, p_documents: [] });
  revalidatePath("/compte");
  if (error) done("/compte", "error", frError(error));
  done("/compte", "ok", "Demande envoyée : l'équipe Transvia va la valider.");
}

export async function topUp(formData: FormData) {
  const amount = Number(formData.get("amount"));
  const { error } = await createClient().rpc("wallet_topup_simulated", { p_amount: amount });
  revalidatePath("/wallet");
  if (error) done("/wallet", "error", frError(error));
  done("/wallet", "ok", "Recharge simulée effectuée (aucun vrai paiement).");
}
