import { NextResponse, type NextRequest } from "next/server";
import { corpRows } from "@/lib/corpRows";
import { cell, csvHeaders, monthRange } from "@/lib/csv";
import { SERVICE_LABELS } from "@/lib/pilotage";

export const dynamic = "force-dynamic";

export async function GET(request: NextRequest) {
  const s = request.nextUrl.searchParams;
  const month = s.get("mois") ?? "";
  const range = monthRange(month);
  const rows = range && (await corpRows(s.get("c") ?? "", range.from, range.to));
  if (!rows) return NextResponse.redirect(new URL("/entreprise?error=Relev%C3%A9%20indisponible%2C%20r%C3%A9essayez", request.url));
  const lines = rows.map((r) => [cell(String(r.paid_at).slice(0, 16).replace("T", " ")), cell(r.who), cell(SERVICE_LABELS[r.service] ?? r.service), cell(r.label), cell(r.reason), r.paid_fcfa, r.returned_fcfa, r.cost_fcfa].join(";"));
  return new NextResponse(`\uFEFF${["Date (Abidjan);Collaborateur;Service;Achat;Motif;Payé FCFA;Remboursé FCFA;Coût FCFA", ...lines].join("\r\n")}\r\n`, { headers: csvHeaders(`entreprise-${month}.csv`) });
}
