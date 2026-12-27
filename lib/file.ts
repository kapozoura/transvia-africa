// File d'attente en gare : motifs et écran d'appel.
export const QUEUE_TOPICS: Record<string, string> = { billet: "Billet", colis: "Colis", bagage: "Bagage", autre: "Autre question" };
export type Board = { company: string; city: string; open: boolean; waiting: number; called: { number: number; desk: string }[] };
