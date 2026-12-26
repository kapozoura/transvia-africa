import { NextResponse, type NextRequest } from "next/server";
import { cell, csvHeaders, monthRange } from "@/lib/csv";
import { FRET_STATUS_LABELS } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

const at = (iso: unknown) => cell(String(iso).slice(0, 16).replace("T", " "));
const status = (s: unknown) => cell(FRET_STATUS_LABELS[String(s)] ?? "Livrée, en litige");
type Row = Record<string, string | number>;
const KINDS = {
  transporteur: {
    fn: "fret_carrier_rows", back: "/fret/chauffeur", file: "fret-transporteur",
    head: "Date (Abidjan);Mission;Plaque;Chauffeur;Trajet;Km;État;Encaissé FCFA;Commission Transvia FCFA;Net FCFA",
    line: (r: Row) => [at(r.ended_at), cell(String(r.ref)), cell(String(r.plate)), cell(String(r.driver)), cell(String(r.trip)), r.km, status(r.status), r.gross_fcfa, r.commission_fcfa, r.net_fcfa],
  },
  entreprise: {
    fn: "fret_company_rows", back: "/fret/entreprise", file: "fret-entreprise",
    head: "Date de paiement (Abidjan);Mission;Collaborateur;Trajet;Poids kg;État;Prix FCFA;Remboursé FCFA;Coût FCFA",
    line: (r: Row) => [at(r.paid_at), cell(String(r.ref)), cell(String(r.who)), cell(String(r.trip)), r.weight_kg, status(r.status), r.price_fcfa, r.refunded_fcfa, r.cost_fcfa],
  },
};

export async function GET(request: NextRequest) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.redirect(new URL("/auth/login?next=/fret", request.url));
  const kind = KINDS[request.nextUrl.searchParams.get("type") === "entreprise" ? "entreprise" : "transporteur"];
  const month = request.nextUrl.searchParams.get("mois") ?? "";
  const range = monthRange(month);
  if (!range) return NextResponse.redirect(new URL(`${kind.back}?error=Choisissez%20un%20mois`, request.url));
  const rows: Row[] = [];
  for (let from = 0; ; from += 1000) {
    const { data, error } = await supabase.rpc(kind.fn, { p_from: range.from, p_to: range.to, p_offset: from });
    if (error) return NextResponse.redirect(new URL(`${kind.back}?error=Relev%C3%A9%20indisponible%2C%20r%C3%A9essayez`, request.url));
    rows.push(...((data ?? []) as Row[]));
    if ((data ?? []).length < 1000) break;
  }
  return new NextResponse(`\uFEFF${[kind.head, ...rows.map((r) => kind.line(r).join(";"))].join("\r\n")}\r\n`, { headers: csvHeaders(`${kind.file}-${month}.csv`) });
}
