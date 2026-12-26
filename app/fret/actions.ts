"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const num = (f: FormData, k: string) => Number(str(f, k).replace(/\s/g, "").replace(",", "."));
// Page de retour : seulement une des pages Fret.
const back = (f: FormData) => (["/fret", "/fret/chauffeur", "/fret/flotte", "/fret/entreprise"].includes(str(f, "from")) ? str(f, "from") : "/fret");

async function call(path: string, fn: string, args: Record<string, unknown>, ok: string | ((data: unknown) => string)) {
  const { data, error } = await createClient().rpc(fn, args);
  revalidatePath("/fret", "layout");
  redirect(`${path}?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : typeof ok === "string" ? ok : ok(data))}`);
}

// ---- Client ----
export async function createMission(f: FormData) {
  const offers = str(f, "mode") === "offres";
  await call("/fret", "fret_create", {
    p_origin: str(f, "origin"), p_destination: str(f, "destination"), p_pickup_address: str(f, "pickup_address"), p_delivery_address: str(f, "delivery_address"),
    p_pickup_date: str(f, "pickup_date"), p_cargo: str(f, "cargo"), p_truck_type: str(f, "truck_type"), p_description: str(f, "description"), p_weight: num(f, "weight"), p_volume: num(f, "volume"),
    p_recipient_name: str(f, "recipient_name"), p_recipient_phone: str(f, "recipient_phone"), p_company: str(f, "company") || null, p_offers: offers,
  }, offers ? "Demande publiée. Vous serez prévenu à chaque offre ; vous payez en choisissant." : "Demande publiée et payée : l'argent est gardé jusqu'à la livraison. Donnez le code à votre destinataire.");
}
export async function cancelMission(f: FormData) { await call("/fret", "fret_cancel", { p_mission: str(f, "mission") }, (n) => (Number(n) > 0 ? `Demande annulée. Remboursement : ${fcfa(Number(n))}.` : "Demande annulée.")); }
export async function chooseOffer(f: FormData) { await call("/fret", "fret_choose", { p_offer: str(f, "offer") }, "Offre choisie et payée. L'argent est gardé jusqu'à la livraison."); }
export async function rateMission(f: FormData) { await call(back(f), "fret_rate", { p_mission: str(f, "mission"), p_stars: num(f, "stars"), p_comment: str(f, "comment") }, "Merci pour votre note."); }
export async function openClaim(f: FormData) { await call(back(f), "fret_claim", { p_mission: str(f, "mission"), p_kind: str(f, "kind"), p_description: str(f, "description") }, (r) => `Litige ${r} enregistré : l'équipe Transvia vous répondra.`); }

// ---- Transporteur ----
export async function addTruck(f: FormData) {
  await call(back(f), "fret_add_truck", { p_plate: str(f, "plate"), p_model: str(f, "model"), p_type: str(f, "truck_type"), p_volume: num(f, "volume"), p_payload: num(f, "payload") },
    "Camion ajouté. Ajoutez maintenant ses papiers : Transvia ne peut pas l'approuver sans eux.");
}
export async function pauseTruck(f: FormData) { const p = str(f, "paused") === "oui"; await call(back(f), "fret_truck_pause", { p_truck: str(f, "truck"), p_paused: p }, p ? "Camion immobilisé." : "Camion remis en service."); }
export async function acceptMission(f: FormData) { await call(back(f), "fret_accept", { p_mission: str(f, "mission"), p_truck: str(f, "truck"), p_driver: str(f, "driver") || null }, "Mission acceptée."); }
export async function sendOffer(f: FormData) {
  await call(back(f), "fret_offer", { p_mission: str(f, "mission"), p_truck: str(f, "truck"), p_driver: str(f, "driver") || null, p_price: Math.round(num(f, "price")), p_note: str(f, "note") }, "Offre envoyée au client.");
}
export async function withdrawOffer(f: FormData) { await call(back(f), "fret_offer_withdraw", { p_mission: str(f, "mission") }, "Offre retirée."); }
export async function carrierCancel(f: FormData) { await call(back(f), "fret_driver_cancel", { p_mission: str(f, "mission") }, "Vous vous êtes désisté : la demande est proposée à d'autres."); }
export async function assignMission(f: FormData) { await call(back(f), "fret_assign", { p_mission: str(f, "mission"), p_truck: str(f, "truck"), p_driver: str(f, "driver") }, "Camion et chauffeur enregistrés."); }
export async function startMission(f: FormData) { await call(back(f), "fret_start", { p_mission: str(f, "mission"), p_measured_kg: Math.round(num(f, "measured")) }, "Marchandise enlevée : bonne route."); }
export async function deliverMission(f: FormData) {
  await call(back(f), "fret_deliver", { p_mission: str(f, "mission"), p_otp: str(f, "otp") },
    (n) => (n === null ? "Livraison confirmée." : Number(n) > 0 ? `Livraison confirmée. ${fcfa(Number(n))} versés sur votre Wallet (commission Transvia de 8 % déduite).` : "Livraison confirmée. L'argent est gardé jusqu'à la décision sur le litige du client."));
}

// ---- Flotte ----
export async function saveFleet(f: FormData) { await call("/fret/flotte", "fret_fleet_save", { p_name: str(f, "name") }, "Nom enregistré."); }
export async function inviteDriver(f: FormData) { await call("/fret/flotte", "fret_driver_invite", { p_email: str(f, "email") }, "Proposition envoyée au chauffeur."); }
export async function endDriver(f: FormData) { await call(back(f), "fret_driver_end", { p_fleet: str(f, "fleet"), p_driver: str(f, "driver") }, "Collaboration terminée."); }
export async function answerFleet(f: FormData) { const y = str(f, "answer") === "oui"; await call("/fret/chauffeur", "fret_driver_answer", { p_fleet: str(f, "fleet"), p_accept: y }, y ? "Vous faites partie de cette flotte." : "Proposition refusée."); }

// ---- Entreprise ----
const E = "/fret/entreprise";
export async function saveCompany(f: FormData) { await call(E, "fret_company_save", { p_name: str(f, "name"), p_rccm: str(f, "rccm") }, "Entreprise enregistrée."); }
export async function inviteMember(f: FormData) { await call(E, "fret_company_invite", { p_email: str(f, "email"), p_cap: Math.round(num(f, "cap")) }, "Invitation envoyée."); }
export async function answerCompany(f: FormData) { const y = str(f, "answer") === "oui"; await call(E, "fret_company_answer", { p_company: str(f, "company"), p_accept: y }, y ? "Vous pouvez maintenant expédier au nom de l'entreprise." : "Invitation refusée."); }
export async function setCap(f: FormData) { await call(E, "fret_company_cap", { p_profile: str(f, "profile"), p_cap: Math.round(num(f, "cap")) }, "Plafond enregistré."); }
export async function removeMember(f: FormData) { await call(E, "fret_company_remove", { p_company: str(f, "company"), p_profile: str(f, "profile") }, "C'est fait. Les expéditions en cours continuent."); }
