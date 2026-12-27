"use server";

import { revalidatePath } from "next/cache";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { buy } from "@/lib/corp";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";
import { TP_KIND_LABELS, fcfa, fmtDate, fmtDay } from "@/lib/roles";

const PASSES = "/transports/titres";
const OPERATOR = "/transports/operateur";
const CONTROL = "/transports/controle";

function done(path: string, key: "ok" | "error", msg: string): never {
  revalidatePath("/transports", "layout");
  redirect(`${path}${path.includes("?") ? "&" : "?"}${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const num = (f: FormData, k: string) => (str(f, k) === "" ? null : Number(str(f, k)));

// ---- Voyageur ----
export async function toggleFavorite(formData: FormData) {
  const zone = str(formData, "zone");
  const { error } = await createClient().rpc("tp_toggle_favorite", { p_line: str(formData, "line") });
  const path = `/transports?zone=${encodeURIComponent(zone)}`;
  if (error) done(path, "error", frError(error));
  revalidatePath("/transports");
  redirect(path);
}
export async function buyPass(formData: FormData) {
  const { error, note } = await buy(formData, "transports", "tp_buy", {
    p_kind: str(formData, "kind"), p_target: str(formData, "target"), p_start: str(formData, "start") || null, p_expected: num(formData, "expected"),
  });
  if (error) done(PASSES, "error", error);
  done(PASSES, "ok", note ? `${note} Montrez le code au contrôleur.` : "Titre acheté. Montrez son QR code au contrôleur.");
}
export async function refundPass(formData: FormData) {
  const { data, error } = await createClient().rpc("tp_refund", { p_pass: str(formData, "pass") });
  if (error) done(PASSES, "error", frError(error));
  done(PASSES, "ok", `${fcfa(data as number)} rendus sur votre Wallet.`);
}

// ---- Opérateur ----
export async function saveOperator(formData: FormData) {
  const { error } = await createClient().rpc("tp_save_operator", {
    p_name: str(formData, "name"), p_day: num(formData, "day"), p_week: num(formData, "week"), p_month: num(formData, "month"),
  });
  if (error) done(OPERATOR, "error", frError(error));
  done(OPERATOR, "ok", "Réseau enregistré.");
}
export async function submitLine(formData: FormData) {
  const names = formData.getAll("stop_name").map(String);
  const zones = formData.getAll("stop_zone").map(String);
  const mins = formData.getAll("stop_min").map(String);
  const stops = names.map((n, i) => ({ name: n.trim(), zone: zones[i], min: mins[i].trim() === "" ? null : Number(mins[i]) })).filter((s) => s.name !== "");
  const { error } = await createClient().rpc("tp_submit_line", {
    p_code: str(formData, "code"), p_mode: str(formData, "mode"), p_first: str(formData, "first"), p_last: str(formData, "last"),
    p_freq: num(formData, "freq"), p_weekend: formData.get("weekend") === "on", p_fare: num(formData, "fare"), p_stops: stops,
  });
  if (error) done(OPERATOR, "error", frError(error));
  done(OPERATOR, "ok", "Ligne envoyée : elle sera visible après validation par Transvia.");
}
export async function updateLine(formData: FormData) {
  const { error } = await createClient().rpc("tp_update_line", {
    p_line: str(formData, "line"), p_first: str(formData, "first"), p_last: str(formData, "last"), p_freq: num(formData, "freq"),
    p_weekend: formData.get("weekend") === "on", p_fare: num(formData, "fare"), p_active: formData.get("active") === "on",
  });
  if (error) done(OPERATOR, "error", frError(error));
  done(OPERATOR, "ok", "Ligne mise à jour : les voyageurs voient déjà le changement.");
}
export async function publishAlert(formData: FormData) {
  const { error } = await createClient().rpc("tp_publish_alert", {
    p_line: str(formData, "line"), p_disruption: str(formData, "level") === "perturbation", p_message: str(formData, "message"),
  });
  if (error) done(OPERATOR, "error", frError(error));
  done(OPERATOR, "ok", "Alerte publiée.");
}
export async function liftAlert(formData: FormData) {
  const { error } = await createClient().rpc("tp_lift_alert", { p_alert: str(formData, "alert") });
  if (error) done(OPERATOR, "error", frError(error));
  done(OPERATOR, "ok", "Alerte levée.");
}
export async function addController(formData: FormData) {
  const { error } = await createClient().rpc("tp_add_controller", { p_email: str(formData, "email") });
  if (error) done(OPERATOR, "error", frError(error));
  done(OPERATOR, "ok", "Contrôleur ajouté : il peut valider les titres depuis la page Contrôle.");
}
export async function removeController(formData: FormData) {
  const { error } = await createClient().rpc("tp_remove_controller", { p_profile: str(formData, "profile") });
  if (error) done(OPERATOR, "error", frError(error));
  done(OPERATOR, "ok", "Contrôleur retiré.");
}

// ---- Contrôle ----
export async function validatePass(formData: FormData) {
  const line = str(formData, "line");
  const path = `${CONTROL}?line=${encodeURIComponent(line)}`;
  const { data, error } = await createClient().rpc("tp_validate", { p_code: str(formData, "code"), p_line: line });
  cookies().set("tv_ligne", line, { path: CONTROL, maxAge: 12 * 3600, httpOnly: true, sameSite: "lax" }); // la ligne reste choisie pour le voyageur suivant
  if (error) done(path, "error", frError(error));
  const r = data?.[0] as { kind: string; holder: string; valid_until: string; previous_check: string | null } | undefined;
  if (!r) done(path, "error", "Contrôle impossible : réessayez.");
  done(path, "ok", `Titre valable : ${TP_KIND_LABELS[r.kind]} de ${r.holder}${r.kind === "ticket" ? "" : `, jusqu'au ${fmtDay(r.valid_until)}`}.${r.previous_check ? ` Déjà contrôlé le ${fmtDate(r.previous_check)} : vérifiez l'identité.` : ""}`);
}
