export const IDEA_TOPICS: Record<string, string> = { application: "Application en général", covoiturage: "Covoiturage", autocar: "Autocar", vtc: "VTC", colis: "Colis", fret: "Fret", location: "Location", transports: "Transports publics", autre: "Autre" };
export const IDEA_STATUS: Record<string, string> = { nouvelle: "Nouvelle", etudiee: "À l'étude", prevue: "Prévue", faite: "Faite", refusee: "Non retenue" };
export type Idea = { id: string; topic: string; body: string; status: string; answer: string | null; published: boolean; votes: number; created_at: string };
