"use server";

import { cookies } from "next/headers";
import { revalidatePath } from "next/cache";
import { LANG_COOKIE } from "@/lib/i18n";
import { isLang } from "@/lib/langs";

export async function setLang(f: FormData) {
  const lang = f.get("lang");
  cookies().set(LANG_COOKIE, isLang(lang) ? lang : "fr", { maxAge: 365 * 86400, sameSite: "lax", path: "/" });
  revalidatePath("/", "layout");
}
