import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

// Lien public d'une campagne : compte la visite, retient l'origine 7 jours pour l'inscription, puis ouvre la page mise en avant.
export async function GET(request: NextRequest, { params }: { params: { code: string } }) {
  const code = params.code.toLowerCase();
  const { data } = /^[a-z0-9-]{3,30}$/.test(code) ? await createClient().rpc("growth_visit", { p_code: code }) : { data: null };
  const path = typeof data === "string" && data.startsWith("/") ? data : null;
  const {
    data: { user },
  } = await createClient().auth.getUser();
  // Un visiteur sans compte arrive sur l'accueil : les pages des services demandent d'être connecté.
  const response = NextResponse.redirect(new URL(path && (user || path === "/transports") ? path : "/", request.url));
  if (path && !user) response.cookies.set("tv_src", code, { maxAge: 7 * 86400, httpOnly: true, sameSite: "lax", secure: true, path: "/" });
  response.headers.set("Cache-Control", "no-store");
  response.headers.set("X-Robots-Tag", "noindex");
  return response;
}
