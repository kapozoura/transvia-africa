"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

export async function decideFretClaim(f: FormData) {
  const accept = f.get("decision") === "accept";
  const { error } = await createClient().rpc("fret_claim_decide", {
    p_claim: String(f.get("claim")), p_accept: accept, p_refund: Number(f.get("refund") ?? 0), p_charge: f.get("charge") === "on", p_end: f.get("end") === "on", p_note: String(f.get("note") ?? ""),
  });
  revalidatePath("/admin/fret");
  redirect(`/admin/fret?${error ? "error" : "ok"}=${encodeURIComponent(error ? frError(error) : "Décision enregistrée : les deux parties sont prévenues.")}`);
}
