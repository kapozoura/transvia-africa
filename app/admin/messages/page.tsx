import Link from "next/link";
import SupportThread, { TICKET_COLUMNS, type Ticket } from "@/components/SupportThread";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

export default async function MessagesPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const [open, others] = await Promise.all([
    supabase.from("support_tickets").select(TICKET_COLUMNS).eq("status", "ouverte").order("updated_at").limit(100),
    supabase.from("support_tickets").select(TICKET_COLUMNS).neq("status", "ouverte").order("updated_at", { ascending: false }).limit(30),
  ]);
  const failed = open.error ?? others.error;
  const todo = (open.data ?? []) as Ticket[];
  const rest = (others.data ?? []) as Ticket[];
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">Messages des utilisateurs</h1><Link href="/admin" className="text-sm font-semibold underline">Validations</Link></div>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {failed && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">Les messages n&apos;ont pas pu être chargés : {failed.message}</p>}
      <h2 className="font-bold">À traiter ({todo.length})</h2>
      {todo.map((t) => <SupportThread key={t.id} ticket={t} admin />)}
      {rest.length > 0 && <h2 className="font-bold">Répondus et terminés</h2>}
      {rest.map((t) => <SupportThread key={t.id} ticket={t} admin />)}
    </div>
  );
}
