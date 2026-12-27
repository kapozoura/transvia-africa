"use server";

import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();
const page = (f: FormData) => `/autocar/file?${new URLSearchParams({ f: str(f, "queue"), g: str(f, "desk"), m: str(f, "topic") })}`;
const go = (path: string, key: "ok" | "error", msg: string): never => redirect(`${path}${path.includes("?") ? "&" : "?"}${key}=${encodeURIComponent(msg)}`);

export async function openQueue(f: FormData) {
  const open = str(f, "open") === "oui";
  const { error } = await createClient().rpc("queue_open", { p_city: str(f, "city"), p_open: open });
  go("/autocar/file", error ? "error" : "ok", error ? frError(error) : open ? "File d'attente ouverte." : "File d'attente fermée.");
}
export async function nextNumber(f: FormData) {
  const { data, error } = await createClient().rpc("queue_next", { p_queue: str(f, "queue"), p_desk: str(f, "desk"), p_topic: str(f, "topic") || null });
  go(page(f), error ? "error" : "ok", error ? frError(error) : data ? `Numéro ${data} appelé.` : "Plus personne n'attend.");
}
export async function closeNumber(f: FormData) {
  const served = str(f, "served") === "oui";
  const { error } = await createClient().rpc("queue_close", { p_queue: str(f, "queue"), p_desk: str(f, "desk"), p_served: served });
  go(page(f), error ? "error" : "ok", error ? frError(error) : served ? "Personne servie." : "Personne absente.");
}
export async function giveNumber(f: FormData) {
  const { data, error } = await createClient().rpc("queue_take", { p_queue: str(f, "queue"), p_topic: str(f, "motif") });
  go(page(f), error ? "error" : "ok", error ? frError(error) : `Numéro ${data} donné : dites-le à la personne.`);
}
export async function takeNumber(f: FormData) {
  const path = `/file/${encodeURIComponent(str(f, "queue"))}`;
  const { error } = await createClient().rpc("queue_take", { p_queue: str(f, "queue"), p_topic: str(f, "motif") });
  if (error) go(path, "error", frError(error));
  redirect(path);
}
export async function leaveQueue(f: FormData) {
  const { error } = await createClient().rpc("queue_leave", { p_queue: str(f, "queue") });
  go(`/file/${encodeURIComponent(str(f, "queue"))}`, error ? "error" : "ok", error ? frError(error) : "Vous avez quitté la file.");
}
