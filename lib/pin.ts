import { createClient } from "@/lib/supabase/server";

export type PinState = { active: boolean; locked_until: string | null; unlocked: boolean; fresh: boolean };
type Answer = { ok: boolean; message?: string } | null;
// Vérifie le code PIN joint à un formulaire de paiement. Renvoie le message à afficher, ou null si tout va bien.
// Sans code saisi on laisse passer : la base refuse elle-même le paiement quand un code est exigé.
export async function unlockPin(f: FormData): Promise<string | null> {
  const pin = String(f.get("pin") ?? "").trim();
  if (!pin) return null;
  const { data, error } = await createClient().rpc("sec_pin_check", { p_pin: pin });
  if (error) return "Un problème technique est survenu : réessayez dans un instant.";
  const r = data as Answer;
  return r?.ok ? null : r?.message ?? "Code PIN faux";
}
