"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { buy } from "@/lib/corp";
import { frError } from "@/lib/errors";
import { unlockPin } from "@/lib/pin";
import { createClient } from "@/lib/supabase/server";
import { fcfa, toIsoZ } from "@/lib/roles";

function done(path: string, key: "ok" | "error", msg: string): never {
  redirect(`${path}?${key}=${encodeURIComponent(msg)}`);
}
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();

export async function holdSeats(formData: FormData) {
  const id = str(formData, "departure");
  const seats = formData.getAll("seat").map(Number);
  if (seats.length === 0) done(`/autocar/${id}`, "error", "Choisissez au moins un siège.");
  const { error } = await createClient().rpc("bus_hold", { p_departure: id, p_seats: seats });
  if (error) done(`/autocar/${id}`, "error", frError(error));
  redirect(`/autocar/${id}`);
}
export async function releaseSeats(formData: FormData) {
  await createClient().rpc("bus_release_hold");
  redirect(`/autocar/${str(formData, "departure")}`);
}
export async function rateBus(formData: FormData) {
  const id = str(formData, "booking");
  const { error } = await createClient().rpc("bus_rate", { p_booking: id, p_stars: Number(formData.get("stars")), p_comment: str(formData, "comment"), p_driver_stars: Number(formData.get("driver_stars")) || null });
  if (error) done(`/autocar/billets/${id}`, "error", frError(error));
  done(`/autocar/billets/${id}`, "ok", "Merci pour votre note.");
}
export async function replyRating(formData: FormData) {
  await company(createClient().rpc("bus_rating_reply", { p_booking: str(formData, "booking"), p_reply: str(formData, "reply") }), "Réponse publiée, le voyageur est prévenu.");
}
export async function hideComment(formData: FormData) {
  const path = `/autocar/${str(formData, "departure")}`;
  const { error } = await createClient().rpc("bus_rating_hide", { p_booking: str(formData, "booking"), p_hidden: true });
  if (error) done(path, "error", frError(error));
  done(path, "ok", "Commentaire masqué.");
}

export async function bookBus(formData: FormData) {
  const id = str(formData, "departure");
  const seats = formData.getAll("seat").map((s) => Number(s)).sort((a, b) => a - b);
  const payload = seats.map((seat, i) => ({ seat, name: str(formData, `name_${i + 1}`), phone: str(formData, `phone_${i + 1}`) }));
  const { data: line } = await createClient().from("bus_departures").select("intl").eq("id", id).maybeSingle();
  if (line?.intl && formData.get("papers") !== "oui") done(`/autocar/${id}`, "error", "Voyage international : confirmez que tous les voyageurs ont leurs papiers.");
  const { data, error, note } = await buy(formData, "autocar", "bus_book", {
    p_departure: id, p_seats: payload, p_baggage_extra: Number(formData.get("baggage") ?? 0),
  });
  if (error) done(`/autocar/${id}`, "error", error);
  revalidatePath("/autocar");
  done(data ? `/autocar/billets/${data}` : "/autocar/billets", "ok", note ?? "Billet confirmé, payé par votre Wallet. L'argent est gardé jusqu'à l'arrivée.");
}

export async function bookBusRide(formData: FormData) {
  const id = str(formData, "booking");
  const { error, note } = await buy(formData, "vtc", "bus_ride_book", {
    p_booking: id, p_kind: str(formData, "kind"), p_zone: str(formData, "zone"), p_station: str(formData, "station") || null, p_category: str(formData, "category"),
  });
  if (error) redirect(`/autocar/billets/${id}?${new URLSearchParams({ vtc: str(formData, "kind"), zone: str(formData, "zone"), station: str(formData, "station"), error })}`);
  done(`/autocar/billets/${id}`, "ok", note ?? "VTC réservé et payé par votre Wallet : nous cherchons un chauffeur et vous prévenons.");
}
export async function setStation(formData: FormData) {
  await company(createClient().rpc("bus_station_set", { p_zone: str(formData, "zone") }), "Quartier de la gare enregistré.");
}

export async function cancelBusBooking(formData: FormData) {
  const { data, error } = await createClient().rpc("bus_cancel_booking", { p_booking: str(formData, "booking") });
  revalidatePath("/autocar/billets");
  if (error) done("/autocar/billets", "error", frError(error));
  done("/autocar/billets", "ok", `Billet annulé. Remboursement : ${fcfa(Number(data))}.`);
}

export async function changeBusBooking(formData: FormData) {
  const id = str(formData, "booking");
  const seats = formData.getAll("seat").map(Number);
  const wrong = await unlockPin(formData);
  if (wrong) done(`/autocar/billets/${id}/modifier`, "error", wrong);
  const { error } = await createClient().rpc("bus_change", { p_booking: id, p_departure: str(formData, "dep"), p_seats: seats, p_expected: Number(formData.get("expected")) });
  revalidatePath("/autocar/billets");
  if (error) done(`/autocar/billets/${id}/modifier`, "error", frError(error));
  done(`/autocar/billets/${id}`, "ok", "Billet modifié : voici vos nouveaux QR codes.");
}
export async function boardCode(formData: FormData) {
  const { data, error } = await createClient().rpc("bus_board_code", { p_code: str(formData, "code") });
  revalidatePath("/autocar/chauffeur");
  if (error) done("/autocar/controle", "error", frError(error));
  done("/autocar/controle", "ok", `${data}.`);
}

// ---- Compagnie ----
async function company(call: PromiseLike<{ error: { message: string; code?: string | null } | null }>, ok: string): Promise<never> {
  const { error } = await call;
  revalidatePath("/autocar/compagnie");
  if (error) done("/autocar/compagnie", "error", frError(error));
  done("/autocar/compagnie", "ok", ok);
}
export async function saveCompany(formData: FormData) {
  await company(createClient().rpc("bus_company_profile", { p_name: str(formData, "name"), p_phone: str(formData, "phone"), p_address: str(formData, "address") }), "Fiche enregistrée.");
}
export async function addTeam(formData: FormData) {
  await company(createClient().rpc("bus_team_add", { p_email: str(formData, "email"), p_role: str(formData, "role") }), "Personne ajoutée à l'équipe.");
}
export async function removeTeam(formData: FormData) {
  await company(createClient().rpc("bus_team_remove", { p_profile: str(formData, "person") }), "Personne retirée de l'équipe.");
}
export async function removeDriver(formData: FormData) {
  await company(createClient().rpc("bus_remove_driver", { p_driver: str(formData, "person") }), "Chauffeur retiré.");
}
export async function setSales(formData: FormData) {
  const open = formData.get("open") === "yes";
  await company(createClient().rpc("bus_set_sales", { p_departure: str(formData, "departure"), p_open: open }), open ? "Vente reprise." : "Vente suspendue : les billets déjà vendus restent valables.");
}
export async function updateDeparture(formData: FormData) {
  const { data, error } = await createClient().rpc("bus_update_departure", {
    p_departure: str(formData, "departure"), p_vehicle: str(formData, "vehicle"), p_departs_at: toIsoZ(str(formData, "departs_at")), p_arrives_at: toIsoZ(str(formData, "arrives_at")), p_price: Number(formData.get("price")),
  });
  revalidatePath("/autocar/compagnie");
  if (error) done("/autocar/compagnie", "error", frError(error));
  done("/autocar/compagnie", "ok", Number(data) > 0 ? `Départ modifié. ${data} billet(s) concerné(s) : les voyageurs sont prévenus.` : "Départ modifié.");
}
export async function registerCompany(formData: FormData) {
  const { error } = await createClient().rpc("bus_register_company", { p_name: str(formData, "name"), p_phone: str(formData, "phone") });
  revalidatePath("/autocar/compagnie");
  if (error) done("/autocar/compagnie", "error", frError(error));
  done("/autocar/compagnie", "ok", "Compagnie enregistrée.");
}
export async function addVehicle(formData: FormData) {
  const { error } = await createClient().rpc("bus_add_vehicle", { p_plate: str(formData, "plate"), p_model: str(formData, "model"), p_seats: Number(formData.get("seats")) });
  revalidatePath("/autocar/compagnie");
  if (error) done("/autocar/compagnie", "error", frError(error));
  done("/autocar/compagnie", "ok", "Autocar ajouté. Ajoutez maintenant ses papiers : Transvia ne peut pas l'approuver sans eux.");
}
export async function addDriver(formData: FormData) {
  const { error } = await createClient().rpc("bus_add_driver", { p_email: str(formData, "email") });
  revalidatePath("/autocar/compagnie");
  if (error) done("/autocar/compagnie", "error", frError(error));
  done("/autocar/compagnie", "ok", "Chauffeur rattaché à la compagnie.");
}
export async function publishDeparture(formData: FormData) {
  const driver = str(formData, "driver");
  const { error } = await createClient().rpc("bus_publish_departure", {
    p_vehicle: str(formData, "vehicle"), p_origin: str(formData, "origin"), p_destination: str(formData, "destination"),
    p_departs_at: toIsoZ(str(formData, "departs_at")), p_arrives_at: toIsoZ(str(formData, "arrives_at")),
    p_price: Number(formData.get("price")), p_driver: driver || null,
  });
  revalidatePath("/autocar/compagnie");
  if (error) done("/autocar/compagnie", "error", frError(error));
  done("/autocar/compagnie", "ok", "Départ publié.");
}
export async function assignDriver(formData: FormData) {
  const { error } = await createClient().rpc("bus_assign_driver", { p_departure: str(formData, "departure"), p_driver: str(formData, "driver") || null });
  revalidatePath("/autocar/compagnie");
  if (error) done("/autocar/compagnie", "error", frError(error));
  done("/autocar/compagnie", "ok", "Chauffeur affecté.");
}
export async function cancelDeparture(formData: FormData) {
  const { error } = await createClient().rpc("bus_cancel_departure", { p_departure: str(formData, "departure") });
  revalidatePath("/autocar/compagnie");
  if (error) done("/autocar/compagnie", "error", frError(error));
  done("/autocar/compagnie", "ok", "Départ annulé, les voyageurs sont remboursés à 100 %.");
}

// ---- Chauffeur (et compagnie) ----
export async function boardTicket(formData: FormData) {
  const { error } = await createClient().rpc("bus_board", { p_departure: str(formData, "departure"), p_ref: str(formData, "ref") });
  revalidatePath("/autocar/chauffeur");
  if (error) done("/autocar/chauffeur", "error", frError(error));
  done("/autocar/chauffeur", "ok", "Billet valide : voyageur embarqué.");
}
export async function reportDelay(formData: FormData) {
  const { error } = await createClient().rpc("bus_report_delay", { p_departure: str(formData, "departure"), p_minutes: Number(formData.get("minutes")) });
  revalidatePath("/autocar/chauffeur");
  if (error) done("/autocar/chauffeur", "error", frError(error));
  done("/autocar/chauffeur", "ok", "Retard enregistré : il apparaît sur les billets des voyageurs.");
}
export async function startDeparture(formData: FormData) {
  const { error } = await createClient().rpc("bus_start_departure", { p_departure: str(formData, "departure") });
  revalidatePath("/autocar/chauffeur");
  if (error) done("/autocar/chauffeur", "error", frError(error));
  done("/autocar/chauffeur", "ok", "Départ démarré.");
}
export async function completeDeparture(formData: FormData) {
  const { data, error } = await createClient().rpc("bus_complete_departure", { p_departure: str(formData, "departure") });
  revalidatePath("/autocar/chauffeur");
  if (error) done("/autocar/chauffeur", "error", frError(error));
  done("/autocar/chauffeur", "ok", `Arrivée enregistrée. ${fcfa(Number(data))} versés à la compagnie (commission Transvia de 8 % déduite).`);
}

// ---- Quais et objets trouvés ----
async function station(fn: string, args: Record<string, unknown>, ok: string | ((n: number) => string)): Promise<never> {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath("/autocar/gare");
  if (error) done("/autocar/gare", "error", frError(error));
  done("/autocar/gare", "ok", typeof ok === "string" ? ok : ok(Number(data ?? 0)));
}
export async function setQuay(f: FormData) { await station("bus_set_quay", { p_departure: str(f, "departure"), p_quay: str(f, "quay") }, (n) => (n > 0 ? `Quai annoncé : ${n} réservation(s) prévenue(s).` : "Quai enregistré.")); }
export async function addFound(f: FormData) { await station("bus_lost_found", { p_description: str(f, "description"), p_shelf: str(f, "shelf") }, "Objet enregistré."); }
export async function answerLostBus(f: FormData) { await station("bus_lost_answer", { p_id: str(f, "id"), p_found: f.get("answer") === "oui", p_note: str(f, "note"), p_shelf: str(f, "shelf") }, "Réponse envoyée au voyageur."); }
export async function returnLostBus(f: FormData) { await station("bus_lost_returned", { p_id: str(f, "id"), p_to: str(f, "to") }, "Objet rendu."); }
export async function declareLostBus(f: FormData) {
  const path = `/autocar/billets/${str(f, "booking")}`;
  const { error } = await createClient().rpc("bus_lost_declare", { p_booking: str(f, "booking"), p_description: str(f, "description") });
  if (error) done(path, "error", frError(error));
  done(path, "ok", "Objet déclaré : la compagnie est prévenue.");
}
