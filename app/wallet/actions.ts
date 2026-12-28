"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { unlockPin } from "@/lib/pin";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const back = (path: string, kind: "ok" | "error", text: string): never => redirect(`${path}?${kind}=${encodeURIComponent(text)}`);
const isId = (s: string) => /^[0-9a-f-]{36}$/.test(s);
const order = (f: FormData) => ({ p_operator: str(f, "operator"), p_amount: Math.round(Number(str(f, "amount").replace(/\s/g, ""))) || 0, p_phone: str(f, "phone"), p_key: str(f, "key") });

export async function startTopUp(f: FormData) {
  if (!isId(str(f, "key"))) back("/wallet", "error", "Une valeur du formulaire est invalide : vérifiez les champs.");
  const { data, error } = await createClient().rpc("pay_start", order(f));
  if (error) back("/wallet", "error", frError(error));
  revalidatePath("/wallet");
  redirect(`/wallet/paiement/${data}`);
}
export async function withdraw(f: FormData) {
  if (!isId(str(f, "key"))) back("/wallet/retrait", "error", "Une valeur du formulaire est invalide : vérifiez les champs.");
  const wrong = await unlockPin(f);
  if (wrong) back("/wallet/retrait", "error", wrong);
  const { data, error } = await createClient().rpc("pay_withdraw", order(f));
  if (error) back("/wallet/retrait", "error", frError(error));
  revalidatePath("/wallet");
  redirect(`/wallet/paiement/${data}`);
}
export async function cancelWithdraw(f: FormData) {
  const id = str(f, "id"), path = isId(id) ? `/wallet/paiement/${id}` : "/wallet";
  const { error } = await createClient().rpc("pay_cancel", { p_id: id });
  revalidatePath("/wallet", "layout");
  back(path, error ? "error" : "ok", error ? frError(error) : "Retrait annulé : l'argent est de retour sur votre Wallet.");
}
export async function fakeAnswer(f: FormData) {
  const id = str(f, "id"), path = isId(id) ? `/wallet/paiement/${id}` : "/wallet";
  const { error } = await createClient().rpc("pay_fake_answer", { p_id: id, p_ok: str(f, "answer") === "oui" });
  if (error) back(path, "error", frError(error));
  redirect(path);
}
