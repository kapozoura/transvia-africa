import type { Metadata } from "next";
import Link from "next/link";
import "./globals.css";
import { createClient } from "@/lib/supabase/server";
import { configured } from "@/lib/roles";
import { signOut } from "@/app/auth/actions";
import DocumentAlerts from "@/components/DocumentAlerts";

export const metadata: Metadata = {
  title: "Transvia Africa",
  description: "Réservez. Voyagez. Suivez. — la plateforme de mobilité et de logistique pour l'Afrique de l'Ouest.",
};

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  let signedIn = false;
  let staff = false;
  if (configured()) {
    const supabase = createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();
    signedIn = Boolean(user);
    if (user) {
      const { data } = await supabase.from("profiles").select("staff_role").eq("id", user.id).maybeSingle();
      staff = Boolean(data?.staff_role);
    }
  }
  return (
    <html lang="fr">
      <body>
        <header className="bg-navy text-white">
          <nav className="mx-auto flex max-w-4xl flex-wrap items-center justify-between gap-y-2 px-4 py-3 text-sm">
            <Link href="/" className="font-extrabold tracking-wide">
              TRANSVIA <span className="text-amber">AFRICA</span>
            </Link>
            <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
              {signedIn ? (
                <>
                  <Link href="/covoiturage" className="hover:text-amber">Covoiturage</Link>
                  <Link href="/autocar" className="hover:text-amber">Autocar</Link>
                  <Link href="/vtc" className="hover:text-amber">VTC</Link>
                  <Link href="/colis" className="hover:text-amber">Colis</Link>
                  <Link href="/fret" className="hover:text-amber">Fret</Link>
                  <Link href="/location" className="hover:text-amber">Location</Link>
                  <Link href="/transports" className="hover:text-amber">Transports</Link>
                  <Link href="/compte" className="hover:text-amber">Mon compte</Link>
                  <Link href="/wallet" className="hover:text-amber">Wallet</Link>
                  {staff && <Link href="/admin" className="font-bold text-amber">Admin</Link>}
                  <form action={signOut}>
                    <button className="hover:text-amber" type="submit">Déconnexion</button>
                  </form>
                </>
              ) : (
                <>
                  <Link href="/transports" className="hover:text-amber">Transports</Link>
                  <Link href="/suivi" className="hover:text-amber">Suivi</Link>
                  <Link href="/auth/login" className="hover:text-amber">Connexion</Link>
                  <Link href="/auth/signup" className="rounded bg-amber px-3 py-1 font-bold text-navy">Créer un compte</Link>
                </>
              )}
            </div>
          </nav>
        </header>
        <main className="mx-auto max-w-4xl px-4 py-6">
          {signedIn && <DocumentAlerts />}
          {children}
        </main>
      </body>
    </html>
  );
}
