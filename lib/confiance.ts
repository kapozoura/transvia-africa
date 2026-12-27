export type Trust = { score: number | null; badges: string[] };
export type TrustDetail = Trust & { done: number; dropped: number; incidents: number; stars: number | null; ratings: number; verified: boolean };
// Taux de réponse aux messages en moins de 24 h, sur 90 jours. rate est vide avant 3 conversations.
export type Rate = { asked: number; rate: number | null; hours: number | null };
