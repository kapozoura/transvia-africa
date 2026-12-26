import { headers } from "next/headers";

export type BusBooking = {
  id: string; ref: string; status: string; total_fcfa: number; fees_fcfa: number; refunded_fcfa: number; baggage_extra: number; created_at: string; departure_id: string;
  origin: string; destination: string; departs_at: string; arrives_at: string; delay_min: number; company: string; phone: string | null; address: string | null; vehicle: string; plate: string;
  free_cancel: boolean; refund_now: number | null; change_fee: number | null;
};
export type BusTicket = { seat_no: number; passenger_name: string; code: string; boarded_at: string | null };
export type BusInfo = { id: string; origin: string; destination: string; departs_at: string; arrives_at: string; delay_min: number; price_fcfa: number; on_sale: boolean; seats: number; vehicle: string; company: string; phone: string | null; address: string | null };

export const TEAM_LABELS: Record<string, string> = { proprietaire: "Propriétaire", gestionnaire: "Gestionnaire", gare: "Agent de gare", chauffeur: "Chauffeur" };
export const siteOrigin = () => {
  const h = headers();
  const host = h.get("x-forwarded-host") ?? h.get("host") ?? "transvia-africa.vercel.app";
  return `${host.startsWith("localhost") ? "http" : "https"}://${host}`;
};
// Pour un champ datetime-local, à l'heure d'Abidjan (GMT).
export const toLocalInput = (iso: string) => new Date(iso).toISOString().slice(0, 16);
