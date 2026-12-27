import type { Metadata, Viewport } from "next";
import Link from "next/link";
import "./globals.css";
import { createClient } from "@/lib/supabase/server";
import { configured } from "@/lib/roles";
import { signOut } from "@/app/auth/actions";
import { setLang } from "@/app/langue";
import BottomNav from "@/components/BottomNav";
import DocumentAlerts from "@/components/DocumentAlerts";
import HeaderMenu from "@/components/HeaderMenu";
import NotificationBell from "@/components/NotificationBell";
import PwaSetup from "@/components/PwaSetup";
import ServiceStripe from "@/components/ServiceStripe";
import { getLang, getT } from "@/lib/i18n";
import { SERVICES } from "@/lib/services";

export const metadata: Metadata = {
  title: "Transvia Africa",
  description: "Réservez. Voyagez. Suivez. — la plateforme de mobilité et de logistique pour l'Afrique de l'Ouest.",
  manifest: "/manifest.webmanifest",
  icons: { icon: "/icons/icon-192.png", apple: "/icons/apple-180.png" },
  appleWebApp: { capable: true, title: "Transvia", statusBarStyle: "black-translucent" },
};
export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover", themeColor: "#12213B" };

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const lang = getLang(), en = lang === "en", t = getT(lang);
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
    <html lang={lang}>
      <body>
        <PwaSetup signedIn={signedIn} />
        <header className="bg-navy pt-[env(safe-area-inset-top)] text-white print:hidden">
          <nav aria-label={t("Menu principal", "Main menu")} className="mx-auto flex max-w-4xl flex-wrap items-center justify-between gap-x-4 gap-y-2 px-4 py-3 text-sm">
            <Link href="/" className="font-extrabold tracking-wide">
              TRANSVIA <span className="text-amber">AFRICA</span>
            </Link>
            <div className="ml-auto flex items-center gap-3">
              {signedIn && <NotificationBell initial={unread} latest={latest} label={t("Notifications", "Notifications")} />}
              <form action={setLang}><button name="lang" value={en ? "fr" : "en"} lang={en ? "fr" : "en"} aria-label={en ? "Passer en français" : "Switch to English"} className="rounded border border-white/40 px-2 py-0.5 font-bold">{en ? "FR" : "EN"}</button></form>
            </div>
            <HeaderMenu label={t("Ouvrir le menu", "Open menu")}>
              {signedIn ? (
                <>
                  {SERVICES.map((s) => <Link key={s.key} href={s.href} className="hover:text-amber">{en ? s.en : s.key === "transports" ? "Transports" : s.fr}</Link>)}
                  <Link href="/voyages" className="hover:text-amber">{t("Mes voyages", "My trips")}</Link>
                  <Link href="/compte" className="hover:text-amber">{t("Mon compte", "My account")}</Link>
                  <Link href="/wallet" className="hover:text-amber">Wallet</Link>
                  <Link href="/securite" className="font-bold hover:text-amber">{t("Sécurité", "Safety")}</Link>
                  <Link href="/aide" className="hover:text-amber">{t("Aide", "Help")}</Link>
                  {staff && <Link href="/admin" className="font-bold text-amber">Admin</Link>}
                  <form action={signOut}>
                    <button className="hover:text-amber" type="submit">{t("Déconnexion", "Sign out")}</button>
                  </form>
                </>
              ) : (
                <>
                  <Link href="/recherche" className="hover:text-amber">{t("Rechercher", "Search")}</Link>
                  <Link href="/transports" className="hover:text-amber">{t("Transports publics", "Public transport")}</Link>
                  <Link href="/suivi" className="hover:text-amber">{t("Suivi", "Tracking")}</Link>
                  <Link href="/aide" className="hover:text-amber">{t("Aide", "Help")}</Link>
                  <Link href="/auth/login" className="hover:text-amber">{t("Connexion", "Sign in")}</Link>
                  <Link href="/auth/signup" className="rounded bg-amber px-3 py-1 text-center font-bold text-navy">{t("Créer un compte", "Create account")}</Link>
                </>
              )}
            </HeaderMenu>
          </nav>
        </header>
        <ServiceStripe en={en} />
        <main className="mx-auto max-w-4xl px-4 py-6">
          {blocked && <p role="alert" className="mb-5 rounded-xl bg-red-50 p-4 text-sm font-semibold text-red-700">Votre compte est bloqué : {blocked}. Ce qui est déjà engagé va à son terme, mais rien de nouveau n&apos;est possible. <Link href="/aide" className="underline">Écrire à l&apos;équipe</Link></p>}
          {signedIn && <div className="print:hidden"><DocumentAlerts /></div>}
          {children}
        </main>
        <footer className="mx-auto flex max-w-4xl flex-wrap gap-x-5 gap-y-2 border-t border-navy/10 px-4 pb-28 pt-6 text-sm sm:pb-6 print:hidden">
          <Link href="/aide" className="underline">{t("Aide et contact", "Help and contact")}</Link>
          <Link href="/conditions" className="underline">{t("Conditions d'utilisation", "Terms of use")}</Link>
          <Link href="/confidentialite" className="underline">{t("Confidentialité", "Privacy")}</Link>
          <Link href="/mentions-legales" className="underline">{t("Mentions légales", "Legal notice")}</Link>
          <span className="text-navy/60">{t("Version de test : aucun paiement réel", "Test version: no real payment")}</span>
        </footer>
        <BottomNav label={t("Navigation", "Navigation")} items={signedIn
          ? [["/", "accueil", t("Accueil", "Home")], ["/recherche", "recherche", t("Rechercher", "Search")], ["/voyages", "voyages", t("Voyages", "Trips")], ["/wallet", "wallet", "Wallet"], ["/compte", "compte", t("Compte", "Account")]]
          : [["/", "accueil", t("Accueil", "Home")], ["/recherche", "recherche", t("Rechercher", "Search")], ["/suivi", "suivi", t("Suivi", "Tracking")], ["/auth/login", "compte", t("Connexion", "Sign in")]]} />
      </body>
    </html>
  );
}
