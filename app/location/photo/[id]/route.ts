import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";

// Ouvre une photo par un lien valable une minute. La base vérifie les droits (annonce publiée, ou personnes de la location).
export async function GET(_: NextRequest, { params }: { params: { id: string } }) {
  const supabase = createClient();
  const { data: path } = await supabase.rpc("rental_photo_path", { p_photo: params.id });
  const signed = path ? (await supabase.storage.from("location").createSignedUrl(path as string, 60)).data?.signedUrl : null;
  if (!signed) return new NextResponse("Photo introuvable.", { status: 404, headers: { "Content-Type": "text/plain; charset=utf-8" } });
  const response = NextResponse.redirect(signed);
  response.headers.set("Cache-Control", "private, max-age=50");
  return response;
}
