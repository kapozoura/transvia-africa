import { cookies } from "next/headers";
import { NextResponse, type NextRequest } from "next/server";
import { safeNext } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

// Arrivée depuis un lien d'e-mail (confirmation de compte ou mot de passe oublié).
export async function GET(request: NextRequest) {
  const code = request.nextUrl.searchParams.get("code");
  const next = safeNext(request.nextUrl.searchParams.get("next") ?? cookies().get("transvia_next")?.value);
  cookies().delete("transvia_next");
  if (code) {
    const { error } = await createClient().auth.exchangeCodeForSession(code);
    if (!error) return NextResponse.redirect(new URL(next, request.url));
  }
  const url = new URL("/auth/login", request.url);
  // Code présent mais échange impossible : lien ouvert sur un autre appareil. L'e-mail, lui, est bien confirmé.
  if (code) url.searchParams.set("ok", "Lien reçu : connectez-vous. Pour un nouveau mot de passe, refaites la demande et ouvrez le lien sur le même appareil.");
  else url.searchParams.set("error", "Ce lien est expiré ou déjà utilisé : refaites la demande.");
  return NextResponse.redirect(url);
}
