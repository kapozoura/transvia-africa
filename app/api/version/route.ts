import { VERSION } from "@/lib/version";

export const dynamic = "force-dynamic";

// Une page restée ouverte compare sa version à celle-ci. Rien de secret : le numéro suit celui du dépôt public.
export function GET() {
  return new Response(VERSION, { headers: { "Content-Type": "text/plain", "Cache-Control": "no-store" } });
}
