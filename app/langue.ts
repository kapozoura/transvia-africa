"use server";

import { cookies } from "next/headers";
import { revalidatePath } from "next/cache";
import { LANG_COOKIE } from "@/lib/i18n";

export async function setLang(f: FormData) {
  cookies().set(LANG_COOKIE, f.get("lang") === "en" ? "en" : "fr", { maxAge: 365 * 86400, sameSite: "lax", path: "/" });
  revalidatePath("/", "layout");
}
