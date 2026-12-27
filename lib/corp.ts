import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { fcfa } from "@/lib/roles";
import { unlockPin } from "@/lib/pin";
import { createClient } from "@/lib/supabase/server";

export type Account = { id: string; name: string; rccm: string | null; my_role: string; status: string; cap_fcfa: number | null; spent_fcfa: number; budget_fcfa: number | null; threshold_fcfa: number | null; services: string[]; total_fcfa: number | null; balance_fcfa: number | null };
export type CorpRequest = { id: string; company: string; mine: boolean; can_decide: boolean; who: string; service: string; label: string; amount_fcfa: number; reason: string; status: string; note: string | null; usable: boolean; created_at: string };
export type Member = { profile_id: string; full_name: string; email: string; role: string; status: string; cap_fcfa: number; spent_fcfa: number };
export type CorpRow = { paid_at: string; who: string; service: string; label: string; reason: string; paid_fcfa: number; returned_fcfa: number; cost_fcfa: number };
export type CorpTotal = { service: string; who: string; orders: number; paid_fcfa: number; returned_fcfa: number; cost_fcfa: number };
export const CORP_ROLES: Record<string, string> = { proprietaire: "Propriétaire", responsable: "Responsable", collaborateur: "Collaborateur" };
export const REQUEST_STATUS: Record<string, string> = { attente: "En attente", accordee: "Accordée", refusee: "Refusée", utilisee: "Utilisée", annulee: "Annulée", expiree: "Accord expiré" };

// Achat payé par le Wallet de la personne (avec un code promo ou non), ou par l'entreprise choisie dans PayBy. La base vérifie les règles et peut demander un accord.
export async function buy(f: FormData, service: string, fn: string, args: Record<string, unknown>): Promise<{ data: unknown; error: string | null; note: string | null }> {
  const wrong = await unlockPin(f);
  if (wrong) return { data: null, error: wrong, note: null };
  const supabase = createClient();
  const company = String(f.get("company") ?? "");
  const promo = String(f.get("promo") ?? "").trim();
  if (promo && company) return { data: null, error: "Un code promo ne s'utilise pas avec un achat payé par l'entreprise : choisissez l'un ou l'autre.", note: null };
  if (promo) {
    const { data, error } = await supabase.rpc("adv_order", { p_service: service, p_args: args, p_code: promo });
    if (error) return { data: null, error: frError(error), note: null };
    const r = data as { id: string; discount: number; paid: number };
    return { data: r.id, error: null, note: `C'est réservé avec votre code promo : ${fcfa(r.paid)} payés, ${fcfa(r.discount)} offerts.` };
  }
  if (!company) {
    const { data, error } = await supabase.rpc(fn, args);
    return { data, error: error ? frError(error) : null, note: null };
  }
  const { data, error } = await supabase.rpc("corp_order", { p_company: company, p_service: service, p_args: args, p_reason: String(f.get("corp_reason") ?? "") });
  if (error) return { data: null, error: frError(error), note: null };
  const r = data as { status: string; amount: number; label: string };
  if (r.status === "attente") redirect(`/entreprise?ok=${encodeURIComponent(`Demande envoyée : ${r.label}, ${fcfa(r.amount)}. Rien n'est encore réservé ni payé : vous serez prévenu de la réponse.`)}`);
  return { data: null, error: null, note: `C'est réservé : ${fcfa(r.amount)} payés par votre entreprise.` };
}
