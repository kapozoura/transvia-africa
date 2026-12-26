"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

function done(path: string, key: "ok" | "error", msg: string): never {
  revalidatePath(path);
  redirect(`${path}?${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();

export async function addContact(formData: FormData) {
  const { error } = await createClient().rpc("sec_contact_add", { p_name: str(formData, "name"), p_phone: str(formData, "phone") });
  if (error) done("/securite", "error", frError(error));
  done("/securite", "ok", "Contact ajouté.");
}
export async function removeContact(formData: FormData) {
  const { error } = await createClient().rpc("sec_contact_remove", { p_id: str(formData, "id") });
  if (error) done("/securite", "error", frError(error));
  done("/securite", "ok", "Contact retiré.");
}
export async function shareTrip(formData: FormData) {
  const { error } = await createClient().rpc("sec_share", { p_service: str(formData, "service"), p_object: str(formData, "object") });
  if (error) done("/securite", "error", frError(error));
  done("/securite", "ok", "Lien créé : envoyez-le à un proche.");
}
export async function stopSharing(formData: FormData) {
  const { error } = await createClient().rpc("sec_unshare", { p_token: str(formData, "token") });
  if (error) done("/securite", "error", frError(error));
  done("/securite", "ok", "Partage arrêté : le lien ne marche plus.");
}
export async function sendReport(formData: FormData) {
  const { data, error } = await createClient().rpc("sec_report", {
    p_service: str(formData, "service"), p_object: str(formData, "object"), p_kind: str(formData, "kind"), p_description: str(formData, "description"),
  });
  if (error) done("/signalements", "error", frError(error));
  done("/signalements", "ok", `Signalement envoyé (${data}). L'équipe Transvia vous répondra ici.`);
}
export async function rateCarpool(formData: FormData) {
  const path = str(formData, "from") === "conducteur" ? "/covoiturage/conducteur" : "/covoiturage/reservations";
  const { error } = await createClient().rpc("sec_rate", { p_booking: str(formData, "booking"), p_stars: Number(formData.get("stars")), p_comment: str(formData, "comment") || null });
  if (error) done(path, "error", frError(error));
  done(path, "ok", "Merci pour votre note.");
}
