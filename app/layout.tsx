import type { Metadata } from "next";
import Link from "next/link";
import "./globals.css";
import { createClient } from "@/lib/supabase/server";
import { configured } from "@/lib/roles";
import { signOut } from "@/app/auth/actions";
import DocumentAlerts from "@/components/DocumentAlerts";
import NotificationBell from "@/components/NotificationBell";

export const metadata: Metadata = {
  title: "Transvia Africa",
  description: "Réservez. Voyagez. Suivez. — la plateforme de mobilité et de logistique pour l'Afrique de l'Ouest.",
};

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  let signedIn = false;
  let staff = false;
  let blocked: string | null = null;
  let unread = 0;
  let latest = 0;
  if (configured()) {
    const supabase = createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();
    signedIn = Boolean(user);
    if (user) {
      const [{ data }, { data: newest, count }] = await Promise.all([
        supabase.from("profiles").select("staff_role, status, blocked_reason").eq("id", user.id).maybeSingle(),
        supabase.from("notifications").select("id", { count: "exact" }).is("read_at", null).order("id", { ascending: false }).limit(1),
      ]);
      unread = count ?? 0;
      latest = newest?.[0]?.id ?? 0;
      staff = Boolean(data?.staff_role);
      if (data?.status === "bloque") blocked = data.blocked_reason ?? "motif non précisé";
    }
  }
  return (
    <html lang="fr">
      <body>
        <header className="bg-navy text-white print:hidden">
          <nav className="mx-auto flex max-w-4xl flex-wrap items-center justify-between gap-y-2 px-4 py-3 text-sm">
            <Link href="/" className="font-extrabold tracking-wide">
              TRANSVIA <span className="text-amber">AFRICA</span>
            </Link>
            <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
              {signedIn ? (
                <>
                  <NotificationBell initial={unread} latest={latest} />
                  <Link href="/covoiturage" className="hover:text-amber">Covoiturage</Link>
                  <Link href="/autocar" className="hover:text-amber">Autocar</Link>
                  <Link href="/vtc" className="hover:text-amber">VTC</Link>
                  <Link href="/colis" className="hover:text-amber">Colis</Link>
                  <Link href="/fret" className="hover:text-amber">Fret</Link>
                  <Link href="/location" className="hover:text-amber">Location</Link>
                  <Link href="/transports" className="hover:text-amber">Transports</Link>
                  <Link href="/compte" className="hover:text-amber">Mon compte</Link>
                  <Link href="/wallet" className="hover:text-amber">Wallet</Link>
                  <Link href="/securite" className="font-bold hover:text-amber">Sécurité</Link>
                  <Link href="/aide" className="hover:text-amber">Aide</Link>
                  {staff && <Link href="/admin" className="font-bold text-amber">Admin</Link>}
                  <form action={signOut}>
                    <button className="hover:text-amber" type="submit">Déconnexion</button>
                  </form>
                </>
              ) : (
                <>
                  <Link href="/transports" className="hover:text-amber">Transports</Link>
                  <Link href="/suivi" className="hover:text-amber">Suivi</Link>
                  <Link href="/aide" className="hover:text-amber">Aide</Link>
                  <Link href="/auth/login" className="hover:text-amber">Connexion</Link>
                  <Link href="/auth/signup" className="rounded bg-amber px-3 py-1 font-bold text-navy">Créer un compte</Link>
                </>
              )}
            </div>
          </nav>
        </header>
        <main className="mx-auto max-w-4xl px-4 py-6">
          {blocked && <p role="alert" className="mb-5 rounded-xl bg-red-50 p-4 text-sm font-semibold text-red-700">Votre compte est bloqué : {blocked}. Ce qui est déjà engagé va à son terme, mais rien de nouveau n&apos;est possible. <Link href="/aide" className="underline">Écrire à l&apos;équipe</Link></p>}
          {signedIn && <div className="print:hidden"><DocumentAlerts /></div>}
          {children}
        </main>
        <footer className="mx-auto print:hidden flex max-w-4xl flex-wrap gap-x-5 gap-y-2 border-t border-navy/10 px-4 py-6 text-sm">
          <Link href="/aide" className="underline">Aide et contact</Link>
          <Link href="/conditions" className="underline">Conditions d&apos;utilisation</Link>
          <Link href="/confidentialite" className="underline">Confidentialité</Link>
          <Link href="/mentions-legales" className="underline">Mentions légales</Link>
          <span className="text-navy/60">Version de test : aucun paiement réel</span>
        </footer>
      </body>
    </html>
  );
}
