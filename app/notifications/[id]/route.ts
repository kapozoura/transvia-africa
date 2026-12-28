import { revalidatePath } from "next/cache";
import { NextResponse, type NextRequest } from "next/server";
import { safeNext } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

// Ouverture depuis une alerte de l'appareil : marque la notification comme lue et mène à la bonne page.
export async function GET(request: NextRequest, { params }: { params: { id: string } }) {
  const id = Number(params.id);
  const { data } = Number.isSafeInteger(id) && id > 0 ? await createClient().rpc("notif_read", { p_id: id }) : { data: null };
  revalidatePath("/", "layout");
  return NextResponse.redirect(new URL(safeNext(data as string | null, "/notifications"), request.url));
}
