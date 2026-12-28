"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

const str = (f: FormData, k: string) => String(f.get(k) ?? "").trim();

export async function savePlace(f: FormData) {
  const token = str(f, "token").replace(/[^0-9a-f]/g, ""), lat = str(f, "depart_lat"), lon = str(f, "depart_lon");
  const { error } = await createClient().rpc("point_link_set", { p_token: token, p_lat: lat ? Number(lat) : null, p_lon: lon ? Number(lon) : null, p_note: str(f, "depart_note") });
  const path = `/lieu/${token}`;
  revalidatePath(path);
  redirect(`${path}?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : "Merci : le lieu est enregistré. Le coursier le verra.")}`);
}
