import { NextResponse, type NextRequest } from "next/server";
import { cell, csvHeaders } from "@/lib/csv";
import { ENTRY_LABELS, period } from "@/lib/pilotage";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
type Entry = { id: number; created_at: string; who: string; email: string; kind: string; label: string; amount_fcfa: number; balance_after: number; author: string | null };

export async function GET(request: NextRequest) {
  const supabase = createClient();
  const s = request.nextUrl.searchParams;
  const { from, to } = period({ du: s.get("du") ?? "", au: s.get("au") ?? "" });
  const type = s.get("type") ?? "";
  const rows: Entry[] = [];
  for (let after = 0; ; ) {
    const { data, error } = await supabase.rpc("fin_journal", { p_from: from, p_to: to, p_kind: ENTRY_LABELS[type] ? type : null, p_query: (s.get("q") ?? "").slice(0, 80), p_after: after, p_limit: 1000 });
    if (error) return NextResponse.redirect(new URL("/admin/finance?error=Journal%20indisponible%2C%20r%C3%A9essayez", request.url));
    const page = (data ?? []) as Entry[];
    rows.push(...page);
    if (page.length < 1000) break;
    after = page[page.length - 1].id;
  }
  const lines = rows.map((e) => [e.id, cell(e.created_at.slice(0, 16).replace("T", " ")), cell(e.who), cell(e.email), cell(ENTRY_LABELS[e.kind] ?? e.kind), cell(e.label), e.amount_fcfa, e.balance_after, cell(e.author ?? "")].join(";"));
  return new NextResponse(`\uFEFF${["N°;Date (Abidjan);Personne;E-mail;Type;Libellé;Montant FCFA;Solde après FCFA;Fait par", ...lines].join("\r\n")}\r\n`, { headers: csvHeaders(`transvia-journal-${from}-${to}.csv`) });
}
