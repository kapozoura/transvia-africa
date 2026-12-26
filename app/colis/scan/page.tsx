import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

// Étiquette scannée : chacun arrive sur l'espace où il peut agir sur ce colis.
export default async function ScanPage({ searchParams }: { searchParams: { c?: string } }) {
  const ref = (searchParams.c ?? "").toUpperCase();
  if (!/^TVC-[0-9A-Z]{6}$/.test(ref)) redirect("/suivi");
  const supabase = createClient();
  const [missions, relay, parcel] = await Promise.all([
    supabase.rpc("colis_my_missions"), supabase.rpc("colis_relay_parcels"),
    supabase.from("colis_parcels").select("sender_id").eq("ref", ref).maybeSingle(),
  ]);
  const has = (rows: unknown) => ((rows ?? []) as { ref: string }[]).some((r) => r.ref === ref);
  if (has(relay.data)) redirect(`/colis/relais?ref=${ref}`);
  if (has(missions.data)) redirect(`/colis/coursier?ref=${ref}`);
  const { data: auth } = await supabase.auth.getUser();
  if (parcel.data && parcel.data.sender_id !== auth.user?.id) redirect(`/colis/gare?ref=${ref}`);
  redirect(`/suivi?ref=${ref}`);
}
