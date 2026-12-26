export type Truck = {
  id: string; plate: string; model: string; truck_type: string; volume_m3: number; payload_kg: number; approved: boolean; paused: boolean; problem: string | null;
  loads: { origin: string; destination: string; date: string; free_on: string; started: boolean; missions: number; left_m3: number; left_kg: number }[] | null;
  missions: number; km: number; gross_fcfa: number; commission_fcfa: number; net_fcfa: number;
};
export type OpenMission = {
  id: string; origin: string; destination: string; pickup_address: string; delivery_address: string; pickup_date: string; cargo_type: string; truck_type: string; description: string;
  weight_kg: number; volume_m3: number; km: number; price_fcfa: number; net_fcfa: number; offers_mode: boolean; back: string | null; trucks: { id: string; plate: string }[]; my_price: number | null; client_stars: number | null; client_ratings: number;
};
export type Job = {
  id: string; ref: string; status: string; origin: string; destination: string; pickup_address: string; delivery_address: string; pickup_date: string; truck_type: string; description: string; weight_kg: number; measured_weight_kg: number | null; volume_m3: number;
  net_fcfa: number | null; client: string; client_phone: string | null; recipient_name: string; recipient_phone: string | null; truck_id: string; plate: string; driver_id: string; driver: string; i_drive: boolean; i_carry: boolean; fleet: string | null;
  claim_open: boolean; can_claim: boolean; held: boolean; rated: number | null; end_reason: string | null; ended_at: string | null;
};
export type Shipment = {
  id: string; ref: string; status: string; offers_mode: boolean; paid: boolean; origin: string; destination: string; pickup_date: string; truck_type: string; description: string; weight_kg: number; volume_m3: number; price_fcfa: number; refunded_fcfa: number;
  recipient_name: string; recipient_phone: string; otp: string | null; company: string | null; by_name: string | null; carrier: string | null; driver: string | null; driver_phone: string | null; truck: string | null; offers: number; refund_now: number | null; late: boolean;
  claim_open: boolean; can_claim: boolean; held: boolean; rated: number | null; end_reason: string | null; ended_at: string | null;
};
export type Offer = { id: string; carrier: string; fleet: boolean; stars: number | null; ratings: number; delivered: number; dropped: number; truck: string; price_fcfa: number; note: string | null; since: string };
export type Person = { driver_id: string; full_name: string; phone: string | null; status: string; me: boolean; problem: string | null; upcoming: number; delivered: number; km: number; stars: number | null; ratings: number; dropped: number };
export type Company = { id: string; name: string; rccm: string | null; mine: boolean; status: string; cap_fcfa: number | null; spent_fcfa: number };
export const starsText = (stars: number | null, ratings: number) => (stars ? `${String(stars).replace(".", ",")} ★ (${ratings} avis)` : "pas encore d'avis");
export const num = (n: number) => new Intl.NumberFormat("fr-FR").format(Number(n));
