import { NextResponse, type NextRequest } from "next/server";

export const dynamic = "force-dynamic";

// Lien d'invitation : retient le code du parrain 7 jours, puis ouvre l'inscription. Le code est vérifié à la création du compte.
export function GET(request: NextRequest, { params }: { params: { code: string } }) {
  const code = params.code.toUpperCase();
  const response = NextResponse.redirect(new URL("/auth/signup", request.url));
  if (/^[A-Z]{1,8}[0-9]{5}$/.test(code)) response.cookies.set("tv_ref", code, { maxAge: 7 * 86400, httpOnly: true, sameSite: "lax", secure: true, path: "/" });
  response.headers.set("Cache-Control", "no-store");
  response.headers.set("X-Robots-Tag", "noindex");
  return response;
}
