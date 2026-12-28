// Dialogue avec l'opérateur de paiement. Un vrai opérateur (CinetPay, PayDunya…) s'ajoute ici : trois fonctions à écrire, rien d'autre à changer.
export type PayJob = { id: string; job: "creer" | "verifier" | "verser" | "verifier_versement"; ref: string; operator: string; amount: number; phone: string; live: boolean; provider_ref: string | null; fake: "accepte" | "refuse" | null };
export type PayAnswer = { id: string; state: "cree" | "attente" | "envoye" | "reussi" | "echoue" | "absent"; amount?: number; fee?: number; url?: string; provider_ref?: string; reason?: string };
type Reply = Omit<PayAnswer, "id">;
export interface Provider {
  create(j: PayJob): Promise<Reply>; // ouvre un paiement : renvoie la page où la personne donne son accord
  status(j: PayJob): Promise<Reply>; // demande à l'opérateur où en est un paiement ou un versement, d'après notre référence
  payout(j: PayJob): Promise<Reply>; // envoie l'argent d'un retrait ; notre référence évite un double envoi
}

// Faux opérateur : aucun argent réel. Il prend 1 % comme un vrai ; un retrait vers un numéro finissant par 0000 échoue.
const fee = (n: number) => Math.round(n * 0.01);
const FAKE: Provider = {
  create: async (j) => ({ state: "cree", url: `/wallet/paiement/${j.id}/operateur`, provider_ref: `ESSAI-${j.ref}` }),
  status: async (j) => j.fake === "accepte" ? { state: "reussi", amount: j.amount, fee: fee(j.amount) } : j.fake === "refuse" ? { state: "echoue", reason: j.job === "verifier" ? "Paiement refusé sur le téléphone" : "Ce numéro n'a pas de compte" } : { state: "attente" },
  payout: async (j) => ({ state: "envoye", provider_ref: `ESSAI-${j.ref}` }),
};
const REAL: Provider | null = null;

const limit = <T,>(p: Promise<T>, ms: number) => Promise.race([p, new Promise<never>((_, no) => setTimeout(() => no(new Error("délai dépassé")), ms))]);

// Sans réponse claire on ne conclut rien : la base reposera la question. Jamais « échoué » sur une simple panne.
export async function runJob(j: PayJob, real: Provider | null = REAL): Promise<PayAnswer | null> {
  const p = j.live ? real : FAKE;
  if (!p) return null;
  try {
    return { ...(await limit(j.job === "creer" ? p.create(j) : j.job === "verser" ? p.payout(j) : p.status(j), 12000)), id: j.id };
  } catch (e) {
    console.error("paiement", j.ref, j.job, e instanceof Error ? e.message : e);
    return null;
  }
}
