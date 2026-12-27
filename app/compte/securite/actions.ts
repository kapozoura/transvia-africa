"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const PAGE = "/compte/securite";
function done(key: "ok" | "error", msg: string): never { revalidatePath(PAGE); redirect(`${PAGE}?${key}=${encodeURIComponent(msg)}`); }
const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
async function pin(fn: string, args: Record<string, unknown>, ok: string): Promise<never> {
  const { data, error } = await createClient().rpc(fn, args);
  if (error) done("error", frError(error));
  const r = data as { ok: boolean; message?: string };
  if (!r.ok) done("error", r.message ?? "Code PIN faux");
  done("ok", ok);
}
export async function setPin(f: FormData) {
  if (str(f, "new") !== str(f, "again")) done("error", "Les deux codes sont différents.");
  await pin("sec_pin_set", { p_new: str(f, "new"), p_old: str(f, "old") || null }, "Code PIN enregistré : il sera demandé avant chaque paiement.");
}
export async function removePin(f: FormData) { await pin("sec_pin_remove", { p_old: str(f, "old") || null }, "Code PIN retiré."); }
export async function closeDevice(f: FormData) {
  const { data, error } = await createClient().rpc("sec_device_close", { p_id: str(f, "id") || null });
  if (error) done("error", frError(error));
  done("ok", Number(data) > 0 ? "Appareil déconnecté." : "Aucun autre appareil connecté.");
}
