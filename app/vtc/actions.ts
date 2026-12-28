"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { buy } from "@/lib/corp";
import { frError } from "@/lib/errors";
import { fcfa, toIsoZ } from "@/lib/roles";
import { unlockPin } from "@/lib/pin";
import { createClient } from "@/lib/supabase/server";

function done(path: string, key: "ok" | "error", msg: string): never {
  redirect(`${path}?${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();

export async function requestRide(formData: FormData) {
  const at = str(formData, "at");
  const other = str(formData, "who") === "autre";
  const { data, error, note } = await buy(formData, "vtc", "vtc_book", {
    p_pickup: str(formData, "pickup"), p_dropoff: str(formData, "dropoff"), p_category: str(formData, "category"),
    p_stops: formData.getAll("stop").map(String).filter(Boolean), p_at: at ? toIsoZ(at) : null,
    p_name: other ? str(formData, "name") || "?" : null, p_phone: other ? str(formData, "phone") : null,
  });
  revalidatePath("/vtc");
  if (error) done("/vtc", "error", error);
  // La course est payée : un point refusé ne l'annule pas, on le dit seulement.
  if (SIDES.some((s) => hasSpot(formData, s))) {
    const db = createClient();
    const ride = typeof data === "string" ? data : (await db.from("vtc_rides").select("id").eq("passenger_id", (await db.auth.getUser()).data.user!.id).order("created_at", { ascending: false }).limit(1).maybeSingle()).data?.id;
    if (await writeSpots(formData, ride)) done("/vtc", "error", "Course réservée et payée, mais le lieu exact n'a pas été enregistré : ajoutez-le ci-dessous.");
  }
  done("/vtc", "ok", note ?? (at ? "Course programmée et payée par votre Wallet : nous cherchons un chauffeur et vous prévenons." : "Course demandée et payée par votre Wallet : recherche d'un chauffeur."));
}
// Lieu exact : point sur la carte, repère écrit, ou les deux.
const SIDES = ["depart", "arrivee"] as const;
const hasSpot = (f: FormData, s: string) => !!(str(f, `${s}_lat`) || str(f, `${s}_note`));
async function writeSpots(f: FormData, ride: string): Promise<string | null> {
  const db = createClient();
  for (const s of SIDES) {
    if (!f.has(`${s}_note`)) continue;
    const lat = str(f, `${s}_lat`), lon = str(f, `${s}_lon`);
    const { error } = await db.rpc("vtc_spot_set", { p_ride: ride, p_side: s, p_lat: lat ? Number(lat) : null, p_lon: lon ? Number(lon) : null, p_note: str(f, `${s}_note`) });
    if (error) return frError(error);
  }
  return null;
}
export async function saveSpots(formData: FormData) {
  const wrong = await writeSpots(formData, str(formData, "ride"));
  revalidatePath("/vtc");
  if (wrong) done("/vtc", "error", wrong);
  done("/vtc", "ok", SIDES.some((s) => hasSpot(formData, s)) ? "Lieu exact enregistré : le chauffeur de la course le verra." : "Lieu exact effacé.");
}
export async function cancelRide(formData: FormData) {
  const { data, error } = await createClient().rpc("vtc_cancel_ride", { p_ride: str(formData, "ride") });
  revalidatePath("/vtc");
  if (error) done("/vtc", "error", frError(error));
  done("/vtc", "ok", `Course annulée. Remboursement : ${fcfa(Number(data))}.`);
}
export async function rateRide(formData: FormData) {
  const { error } = await createClient().rpc("vtc_rate", { p_ride: str(formData, "ride"), p_rating: Number(formData.get("rating")), p_comment: str(formData, "comment") });
  revalidatePath("/vtc");
  if (error) done("/vtc", "error", frError(error));
  done("/vtc", "ok", "Merci pour votre note.");
}

// ---- Chauffeur ----
export async function addVtcVehicle(formData: FormData) {
  const { error } = await createClient().rpc("vtc_add_vehicle", {
    p_plate: str(formData, "plate"), p_model: str(formData, "model"), p_category: str(formData, "category"), p_seats: Number(formData.get("seats")),
  });
  revalidatePath("/vtc/chauffeur");
  if (error) done("/vtc/chauffeur", "error", frError(error));
  done("/vtc/chauffeur", "ok", "Véhicule ajouté. Ajoutez maintenant ses papiers : Transvia ne peut pas l'approuver sans eux.");
}
export async function goOnline(formData: FormData) {
  const online = formData.get("online") === "yes";
  const { error } = await createClient().rpc("vtc_set_online", {
    p_online: online, p_vehicle: online ? str(formData, "vehicle") : null, p_zone: online ? str(formData, "zone") : null,
  });
  revalidatePath("/vtc/chauffeur");
  if (error) done("/vtc/chauffeur", "error", frError(error));
  done("/vtc/chauffeur", "ok", online ? "Vous êtes en ligne." : "Vous êtes hors ligne.");
}
export async function acceptRide(formData: FormData) {
  const { error } = await createClient().rpc("vtc_accept", { p_ride: str(formData, "ride") });
  revalidatePath("/vtc/chauffeur");
  if (error) done("/vtc/chauffeur", "error", frError(error));
  done("/vtc/chauffeur", "ok", "Course acceptée.");
}
export async function arriveRide(formData: FormData) {
  const { error } = await createClient().rpc("vtc_arrive", { p_ride: str(formData, "ride") });
  revalidatePath("/vtc/chauffeur");
  if (error) done("/vtc/chauffeur", "error", frError(error));
  done("/vtc/chauffeur", "ok", "Passager prévenu de votre arrivée.");
}
export async function startRide(formData: FormData) {
  const { error } = await createClient().rpc("vtc_start", { p_ride: str(formData, "ride"), p_pin: str(formData, "pin") });
  revalidatePath("/vtc/chauffeur");
  if (error) done("/vtc/chauffeur", "error", frError(error));
  done("/vtc/chauffeur", "ok", "Code valide : course démarrée.");
}
export async function completeRide(formData: FormData) {
  const { data, error } = await createClient().rpc("vtc_complete", { p_ride: str(formData, "ride") });
  revalidatePath("/vtc/chauffeur");
  if (error) done("/vtc/chauffeur", "error", frError(error));
  done("/vtc/chauffeur", "ok", `Course terminée. ${fcfa(Number(data))} crédités sur votre Wallet (commission Transvia de 8 % déduite).`);
}
export async function driverCancel(formData: FormData) {
  const { data, error } = await createClient().rpc("vtc_driver_cancel", { p_ride: str(formData, "ride") });
  revalidatePath("/vtc/chauffeur");
  if (error) done("/vtc/chauffeur", "error", frError(error));
  done("/vtc/chauffeur", "ok", data ? "Course rendue : elle est proposée à d'autres chauffeurs." : "Course annulée : le passager est remboursé.");
}

// Appel simple, puis retour sur la page avec un message.
async function call(path: string, fn: string, args: Record<string, unknown>, ok: string | ((n: number) => string)): Promise<never> {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath(path.split("?")[0]);
  if (error) done(path, "error", frError(error));
  done(path, "ok", typeof ok === "string" ? ok : ok(Number(data ?? 0)));
}
const D = "/vtc/chauffeur", F = "/vtc/flotte";
const moved = (n: number) => (n > 0 ? ` ${n} course(s) programmée(s) proposée(s) à d'autres chauffeurs.` : "");

export async function acceptScheduled(f: FormData) { await call(D, "vtc_accept_scheduled", { p_ride: str(f, "ride"), p_vehicle: str(f, "vehicle") }, "Course programmée réservée. Appuyez sur « Je pars » en prenant la route."); }
export async function launchRide(f: FormData) { await call(D, "vtc_launch", { p_ride: str(f, "ride") }, "Bonne route : le passager est prévenu."); }
export async function answerAssignment(f: FormData) { const yes = f.get("answer") === "oui"; await call(D, "vtc_assignment_answer", { p_id: str(f, "id"), p_accept: yes }, yes ? "Véhicule accepté : vous pouvez passer en ligne." : "Proposition refusée."); }
export async function leaveVehicle(f: FormData) { await call(D, "vtc_assignment_end", { p_id: str(f, "id") }, (n) => `Véhicule rendu à la flotte.${moved(n)}`); }
export async function answerLost(f: FormData) { await call(D, "vtc_lost_answer", { p_id: str(f, "id"), p_found: f.get("answer") === "oui", p_note: str(f, "note") }, "Réponse envoyée au passager."); }
export async function declareLost(f: FormData) { await call("/vtc", "vtc_lost_declare", { p_ride: str(f, "ride"), p_description: str(f, "description") }, "Objet déclaré : le chauffeur est prévenu."); }
export async function returnedLost(f: FormData) { await call("/vtc", "vtc_lost_returned", { p_id: str(f, "id") }, "Merci : l'objet est marqué comme rendu."); }

// ---- Courses répétées ----
const S = "/vtc/series";
export async function createSeries(f: FormData) {
  const wrong = await unlockPin(f);
  if (wrong) done(S, "error", wrong);
  const { data, error } = await createClient().rpc("vtc_series_create", {
    p_pickup: str(f, "pickup"), p_dropoff: str(f, "dropoff"), p_category: str(f, "category"), p_stops: [str(f, "stop")].filter(Boolean), p_days: f.getAll("day").map(Number), p_time: str(f, "time") || null,
    p_start: str(f, "start") || null, p_end: str(f, "end") || null, p_name: str(f, "name") || null, p_phone: str(f, "phone") || null,
  });
  revalidatePath(S);
  if (error) done(S, "error", frError(error));
  const n = (data as { booked: number }).booked;
  done(S, "ok", n > 0 ? `C'est programmé. ${n} course(s) déjà réservée(s) et payée(s).` : "C'est programmé. Chaque course sera réservée et payée 48 heures avant.");
}
export async function stopSeries(f: FormData) { await call(S, "vtc_series_stop", { p_series: str(f, "id"), p_cancel: f.get("cancel") === "on" }, (n) => (n > 0 ? `Arrêté : ${n} course(s) annulée(s) et remboursée(s) selon les règles du VTC.` : "Arrêté.")); }

// ---- Flotte ----
export async function saveFleet(f: FormData) { await call(F, "vtc_fleet_save", { p_name: str(f, "name") }, "Nom de la flotte enregistré."); }
export async function addFleetVehicle(f: FormData) {
  await call(F, "vtc_add_vehicle", { p_plate: str(f, "plate"), p_model: str(f, "model"), p_category: str(f, "category"), p_seats: Number(f.get("seats")) }, "Véhicule ajouté. Ajoutez maintenant ses papiers : Transvia ne peut pas l'approuver sans eux.");
}
export async function assignVehicle(f: FormData) { await call(F, "vtc_assign", { p_vehicle: str(f, "vehicle"), p_email: str(f, "email"), p_share: Number(f.get("share")) }, "Proposition envoyée : le chauffeur doit l'accepter."); }
export async function endAssignment(f: FormData) { await call(F, "vtc_assignment_end", { p_id: str(f, "id") }, (n) => `Affectation terminée.${moved(n)}`); }
export async function pauseVehicle(f: FormData) { const p = f.get("paused") === "oui"; await call(F, "vtc_set_paused", { p_vehicle: str(f, "vehicle"), p_paused: p }, (n) => (p ? `Véhicule immobilisé.${moved(n)}` : "Véhicule remis en service.")); }
export async function addMaintenance(f: FormData) { await call(F, "vtc_maint_add", { p_vehicle: str(f, "vehicle"), p_kind: str(f, "kind"), p_due: str(f, "due") || null, p_cost: Number(f.get("cost") || 0), p_note: str(f, "note") }, "Entretien programmé."); }
export async function doneMaintenance(f: FormData) { await call(F, "vtc_maint_done", { p_id: str(f, "id"), p_done: str(f, "done") || null, p_cost: Number(f.get("cost") || 0) }, "Entretien effectué : son coût est déduit de la marge."); }
export async function deleteMaintenance(f: FormData) { await call(F, "vtc_maint_delete", { p_id: str(f, "id") }, "Entretien supprimé."); }

export async function sendRideMessage(f: FormData) {
  const path = `/vtc/messages/${str(f, "ride")}`;
  const { error } = await createClient().rpc("vtc_send", { p_ride: str(f, "ride"), p_body: str(f, "body") });
  revalidatePath(path);
  if (error) done(path, "error", frError(error));
  redirect(path);
}
