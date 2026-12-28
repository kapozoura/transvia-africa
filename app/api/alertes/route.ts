import { createClient } from "@supabase/supabase-js";
import { newKeys, send, type Keys } from "@/lib/alertes";
import { wordOf } from "@/lib/i18n";
import { dirOf, type Lang } from "@/lib/langs";
import { noticeBody, noticeTitle } from "@/lib/notices";

export const dynamic = "force-dynamic";
export const maxDuration = 30;
type Job = { id: number; endpoint: string; p256dh: string; auth: string; lang: Lang; note: number; topic: string; title: string; body: string; ttl: number; unread: number };

const short = (s: string, n: number) => (s.length > n ? `${s.slice(0, n - 1)}…` : s);

// Appelée par la base seulement : sans ticket valable, à usage unique, rien ne se passe.
export async function POST(request: Request) {
  const ticket = ((await request.json().catch(() => null)) as { ticket?: unknown } | null)?.ticket;
  if (typeof ticket !== "string" || !/^[0-9a-f]{64}$/.test(ticket)) return new Response(null, { status: 404 });
  const db = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL!, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await db.rpc("push_take", { p_ticket: ticket });
  if (error) return new Response(null, { status: 404 });
  const { ticket: next, keys, jobs } = data as { ticket: string; keys: Keys | null; jobs: Job[] };
  if (!keys) {
    const k = newKeys();
    const { error: failed } = await db.rpc("push_setup", { p_ticket: next, p_public: k.public, p_private: k.private });
    return Response.json({ cles: !failed });
  }
  const done: number[] = [], gone: number[] = [], queue = [...jobs];
  const worker = async () => {
    for (let j = queue.shift(); j; j = queue.shift()) {
      const fr = j.lang === "fr", w = wordOf(j.lang);
      const text = JSON.stringify({
        title: short(fr ? j.title : noticeTitle(j.title, w), 120), body: short(fr ? j.body : noticeBody(j.body, w, j.title), 300),
        link: `/notifications/${j.note}`, tag: j.topic, unread: j.unread, lang: j.lang, dir: dirOf(j.lang),
      });
      const result = await send(j, text, keys);
      if (result === "fini") done.push(j.id); else if (result === "parti") gone.push(j.id);
    }
  };
  await Promise.all(Array.from({ length: 20 }, worker));
  await db.rpc("push_done", { p_ticket: next, p_done: done, p_gone: gone });
  return Response.json({ envoyees: done.length, retirees: gone.length, restantes: jobs.length - done.length - gone.length });
}
