export const TRIP_OPTIONS: Record<string, string> = {
  climatisation: "Climatisation", musique: "Musique", discussion: "On discute", recharge: "Recharge téléphone", animaux: "Animaux acceptés", non_fumeur: "Non-fumeur", pmr: "Accès fauteuil roulant", siege_enfant: "Siège enfant",
};
export const TRIP_NEEDS: Record<string, string> = { pmr: "Fauteuil roulant", siege_enfant: "Siège enfant", animaux: "Animal" };
export const LUGGAGE_SHORT: Record<string, [string, string]> = { petit: ["petit", "small"], moyen: ["moyen", "medium"], grand: ["grand", "large"] };
export const LUGGAGE: Record<string, string> = { petit: "Petit (sac à dos)", moyen: "Moyen (valise cabine)", grand: "Grand (grosse valise)" };
export const CIRCLE_KINDS: Record<string, string> = { campus: "Campus", entreprise: "Entreprise", evenement: "Événement", quotidien: "Domicile-travail", prive: "Groupe privé" };
export const DAYS: [number, string][] = [[1, "Lun"], [2, "Mar"], [3, "Mer"], [4, "Jeu"], [5, "Ven"], [6, "Sam"], [7, "Dim"]];
export const TRIP_STATUS: Record<string, string> = { ouvert: "ouvert", termine: "terminé", annule: "annulé" };
export type Trip = {
  id: string; origin: string; destination: string; trip_origin: string; trip_destination: string; stops: string[]; departs_at: string; km: number; price_fcfa: number; instant_booking: boolean; seats_left: number;
  driver_name: string; driver_verified: boolean; driver_trips: number; driver_since: string; vehicle: string | null; vehicle_year: number | null; luggage: string; options: string[]; women_only: boolean; circle: string | null; circle_kind: string | null;
  meeting_point: string | null; note: string | null; series_id: string | null; series_left: number | null; mine: boolean; booked: boolean;
};
// Repère simple, calculé sur des faits : identité vérifiée et trajets terminés.
export const driverLevel = (t: { driver_verified: boolean; driver_trips: number }) => (t.driver_trips >= 20 && t.driver_verified ? "Conducteur expérimenté" : t.driver_trips >= 5 ? "Conducteur régulier" : t.driver_trips > 0 ? `${t.driver_trips} trajet(s) terminé(s)` : "Nouveau conducteur");
