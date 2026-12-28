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
const num = (f: FormData, k: string) => (str(f, k) ? Number(str(f, k).replace(",", ".")) : null);
async function call(path: string, fn: string, args: Record<string, unknown>, ok: string | ((data: unknown) => string)): Promise<never> {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath(path);
  if (error) done(path, "error", frError(error));
  done(path, "ok", typeof ok === "string" ? ok : ok(data));
}
// Champs de PlaceFields vers l'objet attendu par la base.
const place = (f: FormData, p: string, mode = str(f, `${p}_mode`)) => ({
  mode, relay: str(f, `${p}_relay`), zone: str(f, `${p}_zone`), address: str(f, `${p}_address`), landmark: str(f, `${p}_landmark`), name: str(f, `${p}_name`), phone: str(f, `${p}_phone`), date: str(f, `${p}_date`), hour: str(f, `${p}_hour`),
});

export async function createParcel(f: FormData) {
  const all = (k: string) => f.getAll(k).map((x) => String(x).trim());
  const weights = all("weight"), sizes = all("size"), values = all("declared");
  const q = new URLSearchParams({ service: str(f, "service"), tier: str(f, "tier") });
  weights.forEach((w, i) => { q.append("weight", w); q.append("size", sizes[i]); });
  const back = `/colis/envoyer/${str(f, "departure")}?${q}`;
  const pickup = place(f, "pick"), delivery = place(f, "deliv");
  const { error, note } = await buy(f, "colis", "colis_send_many", {
    p_departure: str(f, "departure"), p_recipient_name: str(f, "recipient_name"), p_recipient_phone: str(f, "recipient_phone"),
    p_items: weights.map((w, i) => ({ weight: w.replace(",", "."), size: sizes[i], declared: values[i] })), p_service: str(f, "service"),
    p_tier: str(f, "tier"), p_forbidden_ack: f.get("ack") === "on", p_pickup: pickup, p_delivery: delivery,
  });
  if (error) done(back, "error", error);
  if (f.get("keep_fav") === "on") await createClient().rpc("fav_save", { p_id: null, p_kind: "personne", p_name: str(f, "recipient_name"), p_phone: str(f, "recipient_phone") }); // déjà enregistré : sans conséquence
  revalidatePath("/colis");
  const many = weights.length > 1;
  const start = many ? `${weights.length} colis enregistrés et payés.` : "Colis enregistré et payé.";
  const next = pickup.mode === "domicile" ? "Nous cherchons un coursier : vous serez prévenu." : `${many ? "Collez une étiquette sur chacun, puis déposez-les" : "Déposez-le"} ${pickup.mode === "relais" ? "au point relais choisi" : "en gare au moins 1 h avant le départ"}.`;
  done("/colis", "ok", `${note ? `${note} ` : ""}${start} ${next}`);
}
export async function cancelParcel(f: FormData) { await call("/colis", "colis_cancel", { p_parcel: str(f, "parcel") }, "Colis annulé et remboursé."); }
export async function changeLeg(f: FormData) { await call("/colis", "colis_change_leg", { p_leg: str(f, "leg"), p_place: place(f, "pick", "domicile") }, "Adresse et créneau modifiés."); }
export async function saveLegPoint(f: FormData) {
  const lat = str(f, "depart_lat"), lon = str(f, "depart_lon");
  await call("/colis", "point_set_leg", { p_leg: str(f, "leg"), p_lat: lat ? Number(lat) : null, p_lon: lon ? Number(lon) : null }, lat ? "Lieu exact enregistré : le coursier le verra." : "Lieu exact effacé.");
}
export async function legToStation(f: FormData) { await call("/colis", "colis_to_station", { p_leg: str(f, "leg") }, (n) => `C'est noté : passage en gare. ${fcfa(Number(n))} rendus sur votre Wallet.`); }
export async function openClaim(f: FormData) { await call("/colis", "colis_open_claim", { p_parcel: str(f, "parcel"), p_kind: str(f, "kind"), p_description: str(f, "description") }, "Réclamation enregistrée : l'équipe Transvia va l'instruire."); }

// ---- Gare : compagnie, agents et chauffeur ----
const G = "/colis/gare";
export async function receiveParcel(f: FormData) { await call(G, "colis_receive", { p_departure: str(f, "departure"), p_ref: str(f, "ref"), p_weight: num(f, "weight") }, `${str(f, "ref").toUpperCase()} réceptionné et contrôlé.`); }
export async function deliverParcel(f: FormData) { await call(G, "colis_deliver_signed", { p_mode: "gare", p_departure: str(f, "departure"), p_ref: str(f, "ref"), p_leg: null, p_otp: str(f, "otp"), p_name: str(f, "signer") || null, p_path: str(f, "signature") || null }, (n) => `Colis remis au destinataire. ${fcfa(Number(n))} versés à la compagnie (commission Transvia de 12 % déduite).`); }
export async function checkArrival(f: FormData) { await call(G, "colis_check_arrival", { p_departure: str(f, "departure"), p_ref: str(f, "ref"), p_state: str(f, "state"), p_shelf: str(f, "shelf") }, `${str(f, "ref")} contrôlé.`); }
export async function handOver(f: FormData) { await call(str(f, "from") === "relais" ? "/colis/relais" : G, "colis_hand_over", { p_leg: str(f, "leg") }, "Colis remis au coursier."); }
export async function takeBack(f: FormData) { await call(G, "colis_take_back", { p_leg: str(f, "leg"), p_shelf: str(f, "shelf") }, "Colis repris en gare : retrait avec le code."); }
export async function giveBack(f: FormData) {
  const from = str(f, "from");
  await call(from === "relais" ? "/colis/relais" : from === "coursier" ? "/colis/coursier" : G, "colis_give_back", { p_ref: str(f, "ref"), p_otp: str(f, "otp") }, "Colis rendu à l'expéditeur.");
}

// ---- Coursier ----
const C = "/colis/coursier";
export async function saveCourier(f: FormData) { await call(C, "colis_courier_save", { p_city: str(f, "city"), p_zone: str(f, "city") === "Abidjan" ? str(f, "zone") : str(f, "zone_other"), p_vehicle: str(f, "vehicle"), p_plate: str(f, "plate") }, "Fiche enregistrée. Passez en ligne pour être prévenu des missions."); }
export async function courierOnline(f: FormData) { const on = f.get("online") === "oui"; await call(C, "colis_courier_online", { p_online: on }, on ? "Vous êtes en ligne : vous serez prévenu des nouvelles missions." : "Vous êtes hors ligne."); }
export async function takeMission(f: FormData) { await call(C, "colis_take_all", { p_leg: str(f, "leg") }, (n) => (Number(n) > 1 ? `${n} colis du même envoi acceptés : l'adresse est affichée ci-dessous.` : "Mission acceptée : l'adresse est affichée ci-dessous.")); }
export async function untakeMission(f: FormData) { await call(C, "colis_untake", { p_leg: str(f, "leg") }, "Mission rendue : elle est proposée à d'autres coursiers."); }
export async function pickParcel(f: FormData) { await call(C, "colis_pick", { p_leg: str(f, "leg"), p_code: str(f, "code"), p_weight: num(f, "weight") }, "Colis collecté : apportez-le à la gare."); }
export async function deliverHome(f: FormData) { await call(C, "colis_deliver_signed", { p_mode: "domicile", p_departure: null, p_ref: null, p_leg: str(f, "leg"), p_otp: str(f, "otp"), p_name: str(f, "signer") || null, p_path: str(f, "signature") || null }, (n) => (f.get("salaried") ? "Colis livré." : `Colis livré. ${fcfa(Number(n))} sur votre Wallet.`)); }
export async function failDelivery(f: FormData) { await call(C, "colis_leg_fail", { p_leg: str(f, "leg"), p_reason: str(f, "reason") }, (back) => (back ? (f.get("salaried") ? "Rapportez le colis à la gare : l'agent confirme." : "Rapportez le colis à la gare : l'agent confirme et vous êtes payé.") : "Échec noté. Repassez dans deux heures au plus tôt, l'expéditeur est prévenu.")); }

// ---- Point relais ----
const R = "/colis/relais";
export async function saveRelay(f: FormData) {
  await call(R, "colis_relay_save", { p_name: str(f, "name"), p_city: str(f, "city"), p_zone: str(f, "city") === "Abidjan" ? str(f, "zone") : str(f, "zone_other"), p_address: str(f, "address"), p_hours: str(f, "hours"), p_phone: str(f, "phone") }, "Point relais enregistré.");
}
export async function openRelay(f: FormData) { const on = f.get("active") === "oui"; await call(R, "colis_relay_open", { p_active: on }, on ? "Votre point relais accepte les nouveaux colis." : "Plus de nouveaux colis. Ceux déjà prévus restent à traiter."); }
export async function relayReceive(f: FormData) { await call(R, "colis_relay_receive", { p_ref: str(f, "ref"), p_weight: num(f, "weight") }, (s) => (s === "depart" ? "Colis reçu : un coursier viendra le chercher." : "Colis reçu : remettez-le au destinataire contre son code.")); }
export async function relayDeliver(f: FormData) { await call(R, "colis_deliver_signed", { p_mode: "relais", p_departure: null, p_ref: str(f, "ref"), p_leg: null, p_otp: str(f, "otp"), p_name: str(f, "signer") || null, p_path: str(f, "signature") || null }, "Colis remis. 200 FCFA sur votre Wallet."); }

// ---- Coursiers salariés et tournées ----
const back = (f: FormData) => `/colis/tournees?jour=${encodeURIComponent(str(f, "day"))}`;
export async function saveStaff(f: FormData) { await call(back(f), "colis_staff_save", { p_email: str(f, "email"), p_profile: str(f, "person") || null, p_city: str(f, "city"), p_vehicle: str(f, "vehicle"), p_plate: str(f, "plate") }, "Coursier enregistré."); }
export async function staffActive(f: FormData) { const on = f.get("active") === "oui"; await call(back(f), "colis_staff_active", { p_profile: str(f, "person"), p_active: on }, on ? "Coursier de retour." : "Coursier en congé : il termine ses colis, sans nouvelle tournée."); }
export async function removeStaff(f: FormData) { await call(back(f), "colis_staff_remove", { p_profile: str(f, "person") }, "Coursier retiré de l'équipe."); }
export async function assignRound(f: FormData) { await call(back(f), "colis_round_assign", { p_legs: f.getAll("leg").map(String), p_courier: str(f, "courier") || null, p_day: str(f, "day") || null }, (n) => `${n} colis ajouté(s) à la tournée. Le coursier est prévenu.`); }
export async function dropFromRound(f: FormData) { await call(back(f), "colis_round_drop", { p_leg: str(f, "leg") }, "Colis retiré de la tournée."); }
export async function releaseLeg(f: FormData) { await call(back(f), "colis_round_release", { p_leg: str(f, "leg") }, "Colis proposé aux coursiers indépendants."); }
export async function moveInRound(f: FormData) { await call(back(f), "colis_round_move", { p_leg: str(f, "leg"), p_up: f.get("way") === "haut" }, "Ordre de la tournée modifié."); }
export async function sortRound(f: FormData) { await call(back(f), "colis_round_sort", { p_courier: str(f, "courier"), p_day: str(f, "day") }, "Tournée classée par créneau."); }

export async function replyClaim(f: FormData) { await call("/colis/reclamations", "colis_claim_reply", { p_claim: str(f, "claim"), p_body: str(f, "body") }, "Réponse envoyée à l'équipe Transvia et au client."); }
