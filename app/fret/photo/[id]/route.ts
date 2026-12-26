import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";

// Ouvre une photo par un lien valable une minute. Les droits sont vérifiés en base (personnes concernées par la mission).
export async function GET(request: NextRequest, { params }: { params: { id: string } }) {
  const supabase = createClient();
  const { data } = await supabase.rpc("fret_photo_list", { p_mission: request.nextUrl.searchParams.get("mission") ?? "" });
  const photo = ((data ?? []) as { id: string; path: string }[]).find((p) => p.id === params.id);
  const signed = photo ? (await supabase.storage.from("fret").createSignedUrl(photo.path, 60)).data?.signedUrl : null;
  if (!signed) return new NextResponse("Photo introuvable.", { status: 404, headers: { "Content-Type": "text/plain; charset=utf-8" } });
  const response = NextResponse.redirect(signed);
  response.headers.set("Cache-Control", "no-store");
  return response;
}
