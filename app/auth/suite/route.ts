import { NextResponse, type NextRequest } from "next/server";
import { safeNext } from "@/lib/errors";

export const dynamic = "force-dynamic";

// Après la confirmation de l'e-mail : retour à la démarche commencée avant l'inscription, s'il y en a une.
export function GET(request: NextRequest) {
  const saved = request.cookies.get("tv_next")?.value;
  const path = safeNext(saved, `/compte?ok=${encodeURIComponent("E-mail confirmé : bienvenue sur Transvia.")}`);
  const response = NextResponse.redirect(new URL(path, request.url));
  response.cookies.delete("tv_next");
  response.headers.set("Cache-Control", "no-store");
  return response;
}
