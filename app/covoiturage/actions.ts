"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { buy } from "@/lib/corp";
import { frError } from "@/lib/errors";
import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

function done(path: string, key: "ok" | "error", msg: string): never {
  redirect(`${path}${path.includes("?") ? "&" : "?"}${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const list = (f: FormData, k: string) => f.getAll(k).map(String).filter(Boolean);
async function call(path: string, fn: string, args: Record<string, unknown>, ok: string | ((data: unknown) => string)): Promise<never> {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath(path.split("?")[0]);
  if (error) done(path, "error", frError(error));
  done(path, "ok", typeof ok === "string" ? ok : ok(data));
}
const C = "/covoiturage/conducteur", R = "/covoiturage/reservations", G = "/covoiturage/groupes";

// ---- Passager ----
export async function bookTrip(f: FormData) {
  const from = str(f, "from"), to = str(f, "to"), series = f.get("series") === "oui";
  const { data, error, note } = await buy(f, "covoiturage", "carpool_book", {
    p_trip: str(f, "trip"), p_seats: Number(f.get("seats") ?? 1), p_from: from, p_to: to, p_luggage: str(f, "luggage") || "petit", p_needs: list(f, "need"), p_series: series,
  });
  revalidatePath("/covoiturage");
  if (error) done(`/covoiturage/trajet/${str(f, "trip")}?${new URLSearchParams({ from, to })}`, "error", error);
  done(R, "ok", note ?? (series ? `${data} trajet(s) réservé(s). Chaque date peut être annulée séparément.` : "Réservation enregistrée : le montant est gardé jusqu'à la fin du trajet. Si le conducteur doit accepter, vous serez prévenu."));
}
export async function cancelBooking(f: FormData) { await call(R, "carpool_cancel_booking", { p_booking: str(f, "booking") }, (n) => `Réservation annulée. Remboursement : ${fcfa(Number(n))}.`); }

// ---- Conducteur ----
export async function addVehicle(f: FormData) { await call(C, "carpool_vehicle_add", { p_plate: str(f, "plate"), p_model: str(f, "model"), p_color: str(f, "color"), p_year: Number(f.get("year")), p_seats: Number(f.get("seats")) }, "Véhicule ajouté. Ajoutez maintenant ses papiers : Transvia ne peut pas l'approuver sans eux."); }
export async function removeVehicle(f: FormData) { await call(C, "carpool_vehicle_remove", { p_vehicle: str(f, "vehicle") }, "Véhicule retiré."); }
export async function publishTrip(f: FormData) {
  const when = str(f, "departs_at"); // saisi à l'heure d'Abidjan (GMT)
  const days = list(f, "day").map(Number);
  await call(C, "carpool_publish", {
    p_origin: str(f, "origin"), p_destination: str(f, "destination"), p_departs_at: when ? `${when}:00Z` : null, p_seats: Number(f.get("seats")), p_price: Number(f.get("price")), p_instant: f.get("instant") === "on",
    p_vehicle: str(f, "vehicle") || null, p_meeting: str(f, "meeting"), p_stops: list(f, "stop"), p_luggage: str(f, "luggage"), p_options: list(f, "option"), p_women: str(f, "audience") === "femmes",
    p_circle: /^[0-9a-f-]{36}$/.test(str(f, "audience")) ? str(f, "audience") : null, p_note: str(f, "note"), p_days: days.length ? days : null, p_weeks: Number(f.get("weeks") ?? 1),
  }, (n) => (Number(n) > 1 ? `${n} trajets publiés.` : "Trajet publié."));
}
export async function updateTrip(f: FormData) { await call(C, "carpool_update_trip", { p_trip: str(f, "trip"), p_seats: Number(f.get("seats")), p_meeting: str(f, "meeting"), p_note: str(f, "note") }, "Trajet modifié. Les passagers sont prévenus si le lieu a changé."); }
export async function saveMeetingPoint(f: FormData) {
  const lat = str(f, "depart_lat"), lon = str(f, "depart_lon");
  await call(C, "point_set_trip", { p_trip: str(f, "trip"), p_lat: lat ? Number(lat) : null, p_lon: lon ? Number(lon) : null, p_series: f.get("series") === "on" }, lat ? "Point de rencontre placé sur la carte : les passagers le verront." : "Point de rencontre retiré de la carte.");
}
export async function decideBooking(f: FormData) { await call(C, "carpool_decide_booking", { p_booking: str(f, "booking"), p_accept: f.get("decision") === "accept" }, "Décision enregistrée."); }
export async function completeTrip(f: FormData) { await call(C, "carpool_complete_trip", { p_trip: str(f, "trip") }, (n) => `Trajet terminé. ${fcfa(Number(n))} versés sur votre Wallet (commission Transvia de 8 % déduite). Les passagers sans code vérifié sont payés 24 h après le départ, sauf signalement.`); }
export async function cancelTrip(f: FormData) { await call(C, "carpool_cancel_trip", { p_trip: str(f, "trip") }, "Trajet annulé, les passagers sont remboursés."); }
export async function cancelSeries(f: FormData) { await call(C, "carpool_cancel_series", { p_series: str(f, "series") }, (n) => `${n} trajet(s) annulé(s), les passagers sont remboursés.`); }
export async function boardPassenger(f: FormData) {
  const from = str(f, "from") === "scan" ? "/covoiturage/embarquement" : C;
  await call(from, "carpool_board", { p_booking: str(f, "booking"), p_code: str(f, "code") }, (who) => `À bord : ${who}.`);
}

// ---- Groupes et accès ----
export async function createCircle(f: FormData) { await call(G, "carpool_circle_create", { p_name: str(f, "name"), p_kind: str(f, "kind") }, "Groupe créé. Partagez son code avec les personnes concernées."); }
export async function joinCircle(f: FormData) { await call(G, "carpool_circle_join", { p_code: str(f, "code") }, (n) => `Vous avez rejoint « ${n} ».`); }
export async function leaveCircle(f: FormData) { await call(G, "carpool_circle_leave", { p_circle: str(f, "circle"), p_profile: str(f, "profile") || null }, str(f, "profile") ? "Personne retirée. Le code du groupe a changé." : "Vous avez quitté le groupe."); }
export async function closeCircle(f: FormData) { await call(G, "carpool_circle_close", { p_circle: str(f, "circle") }, "Groupe fermé."); }
export async function askWomen(f: FormData) { void f; await call(G, "carpool_women_request", {}, "Demande envoyée : l'équipe vérifie avec votre pièce d'identité."); }

// ---- Messages ----
export async function sendMessage(f: FormData) {
  const p = str(f, "passenger");
  const path = `/covoiturage/messages/${str(f, "trip")}${p ? `?p=${p}` : ""}`;
  const { error } = await createClient().rpc("carpool_send", { p_trip: str(f, "trip"), p_passenger: p || null, p_body: str(f, "body") });
  revalidatePath(path.split("?")[0]);
  if (error) done(path, "error", frError(error));
  redirect(path);
}
