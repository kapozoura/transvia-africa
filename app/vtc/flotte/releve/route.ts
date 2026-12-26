import { NextResponse, type NextRequest } from "next/server";
import { cell, csvHeaders, monthRange } from "@/lib/csv";
import { VTC_STATUS_LABELS } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type Row = { ended_at: string; ref: string; plate: string; driver: string; trip: string; status: string; gross_fcfa: number; commission_fcfa: number; driver_fcfa: number; owner_fcfa: number };

export async function GET(request: NextRequest) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.redirect(new URL("/auth/login?next=/vtc/flotte", request.url));
  const month = request.nextUrl.searchParams.get("mois") ?? "";
  const range = monthRange(month);
  if (!range) return NextResponse.redirect(new URL("/vtc/flotte?error=Choisissez%20un%20mois", request.url));
  const rows: Row[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await supabase.rpc("vtc_fleet_rides", { p_from: range.from, p_to: range.to, p_offset: from });
    if (error) return NextResponse.redirect(new URL("/vtc/flotte?error=Relev%C3%A9%20indisponible%2C%20r%C3%A9essayez", request.url));
    rows.push(...((data ?? []) as Row[]));
    if ((data ?? []).length < 1000) break;
  }
  const lines = rows.map((r) => [cell(r.ended_at.slice(0, 16).replace("T", " ")), cell(r.ref), cell(r.plate), cell(r.driver), cell(r.trip), cell(r.status === "annulee_passager" ? "Annulée par le passager" : VTC_STATUS_LABELS[r.status] ?? r.status), r.gross_fcfa, r.commission_fcfa, r.driver_fcfa, r.owner_fcfa].join(";"));
  return new NextResponse(`\uFEFF${["Date (Abidjan);Course;Plaque;Chauffeur;Trajet;État;Encaissé FCFA;Commission Transvia FCFA;Part chauffeur FCFA;Part flotte FCFA", ...lines].join("\r\n")}\r\n`, {
    headers: csvHeaders(`flotte-vtc-${month}.csv`),
  });
}
