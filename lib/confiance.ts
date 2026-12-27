export type Trust = { score: number | null; badges: string[] };
export type TrustDetail = Trust & { done: number; dropped: number; incidents: number; stars: number | null; ratings: number; verified: boolean };
