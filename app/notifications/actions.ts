"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { safeNext } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

export async function openNotification(formData: FormData) {
  const { data } = await createClient().rpc("notif_read", { p_id: Number(formData.get("id")) });
  revalidatePath("/", "layout");
  redirect(safeNext(data as string | null, "/notifications"));
}
export async function readAll() {
  await createClient().rpc("notif_read", { p_id: null });
  revalidatePath("/", "layout");
  redirect("/notifications");
}
