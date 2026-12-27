import type { CorpRow } from "@/lib/corp";
import { createClient } from "@/lib/supabase/server";

// Toutes les lignes d'un relevé, par pages de 1 000. null si l'accès est refusé.
export async function corpRows(company: string, from: string, to: string): Promise<CorpRow[] | null> {
  const supabase = createClient();
  const rows: CorpRow[] = [];
  for (let offset = 0; ; offset += 1000) {
    const { data, error } = await supabase.rpc("corp_rows", { p_company: company, p_from: from, p_to: to, p_offset: offset });
    if (error) return null;
    rows.push(...((data ?? []) as CorpRow[]));
    if ((data ?? []).length < 1000) return rows;
  }
}
