import { deviceInfo } from "@/lib/device";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

// Note une panne vue dans le navigateur. Seules les pages du site peuvent appeler ; la base nettoie le texte et limite le nombre.
export async function POST(request: Request) {
  if (request.headers.get("sec-fetch-site") !== "same-origin" || Number(request.headers.get("content-length") ?? 0) > 2000) return new Response(null, { status: 404 });
  const b = (await request.json().catch(() => null)) as { kind?: unknown; page?: unknown; message?: unknown } | null;
  if (typeof b?.kind !== "string" || typeof b.page !== "string" || typeof b.message !== "string") return new Response(null, { status: 404 });
  await createClient().rpc("err_report", { p_kind: b.kind, p_page: b.page, p_message: b.message, p_device: deviceInfo().p_agent });
  return new Response(null, { status: 204 });
}
