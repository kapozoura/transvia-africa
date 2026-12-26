import { NextResponse, type NextRequest } from "next/server";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

// Ouvre un document privé par un lien valable une minute. Les droits sont vérifiés en base (propriétaire ou modérateur).
export async function GET(_request: NextRequest, { params }: { params: { id: string } }) {
  const supabase = createClient();
  const { data: path, error } = await supabase.rpc("doc_open", { p_id: params.id });
  if (error) return new NextResponse(frError(error), { status: 404, headers: { "Content-Type": "text/plain; charset=utf-8" } });
  const { data } = await supabase.storage.from("documents").createSignedUrl(path as string, 60);
  if (!data?.signedUrl) return new NextResponse("Document indisponible : réessayez.", { status: 502, headers: { "Content-Type": "text/plain; charset=utf-8" } });
  const response = NextResponse.redirect(data.signedUrl);
  response.headers.set("Cache-Control", "no-store");
  return response;
}
