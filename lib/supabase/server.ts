import { createServerClient, type CookieOptions } from "@supabase/ssr";
import { cookies } from "next/headers";
import { cache } from "react";

// Client Supabase pour les Server Components / Route Handlers / Server
// Actions. Lit et écrit la session via les cookies Next.js, pour que
// l'utilisateur reste connecté entre les navigations côté serveur.
// Une page et ses composants partagent un seul client, et la personne connectée n'est demandée qu'une fois par affichage.
export const createClient = cache(() => {
  const cookieStore = cookies();

  const client = createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    {
      cookies: {
        get(name: string) {
          return cookieStore.get(name)?.value;
        },
        set(name: string, value: string, options: CookieOptions) {
          try {
            cookieStore.set({ name, value, ...options });
          } catch {
            // Appelé depuis un Server Component (lecture seule) : le
            // middleware se charge du rafraîchissement de session dans
            // ce cas — voir middleware.ts.
          }
        },
        remove(name: string, options: CookieOptions) {
          try {
            cookieStore.set({ name, value: "", ...options });
          } catch {
            // idem
          }
        },
      },
    }
  );
  const getUser = client.auth.getUser.bind(client.auth);
  let who: ReturnType<typeof getUser> | null = null;
  client.auth.getUser = (jwt?: string) => (jwt ? getUser(jwt) : (who ??= getUser()));
  return client;
});
