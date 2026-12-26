import { NextResponse, type NextRequest } from "next/server";
import { WALLET_KINDS } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

// Guillemets doublés, et apostrophe devant un texte que le tableur prendrait pour une formule.
const cell = (v: string) => `"${(/^[=+\-@\t]/.test(v) ? `'${v}` : v).replace(/"/g, '""')}"`;

export async function GET(request: NextRequest) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.redirect(new URL("/auth/login?next=/wallet", request.url));
  const month = request.nextUrl.searchParams.get("mois") ?? "";
  if (!/^20\d\d-(0[1-9]|1[0-2])$/.test(month)) return NextResponse.redirect(new URL("/wallet?error=Choisissez%20un%20mois", request.url));
  const start = new Date(`${month}-01T00:00:00Z`);
  const end = new Date(Date.UTC(start.getUTCFullYear(), start.getUTCMonth() + 1, 1));
  const rows: { id: number; amount_fcfa: number; kind: string; label: string; balance_after: number; created_at: string }[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await supabase.from("wallet_entries").select("id, amount_fcfa, kind, label, balance_after, created_at").eq("profile_id", user.id)
      .gte("created_at", start.toISOString()).lt("created_at", end.toISOString()).order("id").range(from, from + 999);
    if (error) return NextResponse.redirect(new URL("/wallet?error=Relev%C3%A9%20indisponible%2C%20r%C3%A9essayez", request.url));
    rows.push(...(data ?? []));
    if ((data ?? []).length < 1000) break;
  }
  const lines = rows.map((r) => [r.id, cell(r.created_at.slice(0, 16).replace("T", " ")), cell(WALLET_KINDS[r.kind] ?? r.kind), cell(r.label), r.amount_fcfa, r.balance_after].join(";"));
  return new NextResponse(`\uFEFF${["Numéro;Date (Abidjan);Opération;Détail;Montant FCFA;Solde FCFA", ...lines].join("\r\n")}\r\n`, {
    headers: { "Content-Type": "text/csv; charset=utf-8", "Content-Disposition": `attachment; filename="releve-transvia-${month}.csv"`, "Cache-Control": "private, no-store" },
  });
}
