import { NextResponse, type NextRequest } from "next/server";
import { cell, csvHeaders } from "@/lib/csv";
import { SERVICE_LABELS, period, type ServiceRow } from "@/lib/pilotage";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export async function GET(request: NextRequest) {
  const q = request.nextUrl.searchParams;
  const { from, to } = period({ du: q.get("du") ?? "", au: q.get("au") ?? "" });
  const { data, error } = await createClient().rpc("pil_services", { p_from: from, p_to: to });
  if (error) return NextResponse.redirect(new URL("/admin/pilotage", request.url));
  const lines = ((data ?? []) as ServiceRow[]).map((r) => [cell(SERVICE_LABELS[r.service]), r.orders, r.volume_fcfa, r.done, r.cancelled, r.running, r.refunded_fcfa, r.partners_fcfa, r.margin_fcfa].join(";"));
  return new NextResponse(`\uFEFF${["Service;Payées;Volume FCFA;Finies;Annulées;En cours;Remboursé FCFA;Partenaires FCFA;Marge FCFA", ...lines].join("\r\n")}\r\n`, { headers: csvHeaders(`transvia-services-${from}-${to}.csv`) });
}
