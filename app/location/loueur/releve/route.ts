import { NextResponse, type NextRequest } from "next/server";
import { cell, csvHeaders, monthRange } from "@/lib/csv";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

type Row = { closed_at: string; ref: string; model: string; plate: string; start_date: string; end_date: string; days: number; status: string; rental_fcfa: number; refund_fcfa: number; commission_fcfa: number; net_fcfa: number; deposit_kept_fcfa: number };

export async function GET(request: NextRequest) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return NextResponse.redirect(new URL("/auth/login?next=/location/loueur", request.url));
  const month = request.nextUrl.searchParams.get("mois") ?? "";
  if (!monthRange(month)) return NextResponse.redirect(new URL("/location/loueur?error=Choisissez%20un%20mois", request.url));
  const { data, error } = await supabase.rpc("rental_statement", { p_month: `${month}-01` });
  if (error) return NextResponse.redirect(new URL("/location/loueur?error=Relev%C3%A9%20indisponible%2C%20r%C3%A9essayez", request.url));
  const lines = ((data ?? []) as Row[]).map((r) => [cell(r.closed_at.slice(0, 16).replace("T", " ")), cell(r.ref), cell(r.model), cell(r.plate), r.start_date, r.end_date, r.days, cell(r.status === "terminee" ? "Terminée" : "Annulée tard"), r.rental_fcfa, r.refund_fcfa, r.commission_fcfa, r.net_fcfa, r.deposit_kept_fcfa].join(";"));
  return new NextResponse(`\uFEFF${["Clôture (Abidjan);Location;Véhicule;Plaque;Du;Au;Jours;État;Prix de location FCFA;Rendu au locataire FCFA;Commission Transvia FCFA;Reçu FCFA;Dédommagement sur caution FCFA", ...lines].join("\r\n")}\r\n`, { headers: csvHeaders(`locations-${month}.csv`) });
}
