import { createClient } from "@supabase/supabase-js";
import { runJob, type PayAnswer, type PayJob } from "@/lib/operateur";

export const dynamic = "force-dynamic";
export const maxDuration = 30;

// Appelée par la base seulement : sans ticket valable, à usage unique, rien ne se passe.
export async function POST(request: Request) {
  const ticket = ((await request.json().catch(() => null)) as { ticket?: unknown } | null)?.ticket;
  if (typeof ticket !== "string" || !/^[0-9a-f]{64}$/.test(ticket)) return new Response(null, { status: 404 });
  const db = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await db.rpc("pay_take", { p_ticket: ticket });
  if (error) return new Response(null, { status: 404 });
  const { ticket: next, jobs } = data as { ticket: string; jobs: PayJob[] };
  const answers = (await Promise.all(jobs.map((j) => runJob(j)))).filter((a): a is PayAnswer => a !== null);
  const { error: failed } = await db.rpc("pay_done", { p_ticket: next, p_results: answers });
  return Response.json({ demandes: jobs.length, reponses: answers.length, enregistre: !failed });
}
