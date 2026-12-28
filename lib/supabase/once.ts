import { createClient } from "@/lib/supabase/server";

type Client = ReturnType<typeof createClient>;
const asked = new WeakMap<Client, Map<string, Promise<unknown>>>();

// Même question posée par chaque formulaire d'une page (code PIN, entreprises qui paient) : une seule lecture par affichage.
// Le client est partagé par une page et jamais entre deux personnes, la mémoire non plus.
export function rpcOnce<T>(fn: string, args: Record<string, string> = {}): Promise<T | null> {
  const client = createClient(), key = fn + JSON.stringify(args);
  let mine = asked.get(client);
  if (!mine) asked.set(client, (mine = new Map()));
  if (!mine.has(key)) mine.set(key, Promise.resolve(client.rpc(fn, args)).then((r) => r.data));
  return mine.get(key) as Promise<T | null>;
}
