import type { Metadata, Viewport } from "next";
import Link from "next/link";
import { Suspense } from "react";
import ErrorWatch from "@/components/ErrorWatch";
import ReportLink from "@/components/ReportLink";
import "./globals.css";
import { createClient } from "@/lib/supabase/server";
import { configured, DONNEES_ESSAI } from "@/lib/roles";
import { signOut } from "@/app/auth/actions";
import BottomNav from "@/components/BottomNav";
import DocumentAlerts from "@/components/DocumentAlerts";
import LangProvider from "@/components/Langue";
import LangMenu from "@/components/LangMenu";
import HeaderMenu from "@/components/HeaderMenu";
import NewVersion from "@/components/NewVersion";
import NotificationBell from "@/components/NotificationBell";
import PwaSetup from "@/components/PwaSetup";
import ServiceStripe, { type Closed } from "@/components/ServiceStripe";
import { clientWords, getLang, getT } from "@/lib/i18n";
import { getTr } from "@/lib/langue";
import { dirOf } from "@/lib/langs";
import { SERVICES } from "@/lib/services";
import { VERSION } from "@/lib/version";

export const metadata: Metadata = {
  title: "Transvia Africa",
  description: "Réservez. Voyagez. Suivez. — la plateforme de mobilité et de logistique pour l'Afrique de l'Ouest.",
  manifest: "/manifest.webmanifest",
  icons: { icon: "/icons/icon-192.png", apple: "/icons/apple-180.png" },
  appleWebApp: { capable: true, title: "Transvia", statusBarStyle: "black-translucent" },
};
export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover", themeColor: "#12213B" };

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const lang = getLang(), t = getT(lang);
  let signedIn = false;
  let staff = false;
  let blocked: string | null = null;
  let unread = 0;
  let latest = 0;
  let closed: Closed[] = [];
  if (configured()) {
    const supabase = createClient();
    const { fmtDate } = getTr();
    const [{ data: { user } }, { data: shut }] = await Promise.all([supabase.auth.getUser(), supabase.rpc("svc_closed")]);
    closed = ((shut ?? []) as Closed[]).map((c) => ({ ...c, until: c.until && fmtDate(c.until) }));
    signedIn = Boolean(user);
    if (user) {
      const [{ data }, { data: newest, count }] = await Promise.all([
        supabase.from("profiles").select("staff_role, status, blocked_reason").eq("id", user.id).maybeSingle(),
        supabase.from("notifications").select("id", { count: "exact" }).is("read_at", null).order("id", { ascending: false }).limit(1),
      ]);
      unread = count ?? 0;
      latest = newest?.[0]?.id ?? 0;
      staff = Boolean(data?.staff_role);
      if (data?.status === "bloque") blocked = data.blocked_reason ?? t("motif non précisé", "no reason given");
    }
  }
  return (
    <html lang={lang} dir={dirOf(lang)}>
      <body>
        <LangProvider lang={lang} words={clientWords(lang)}>
        <a href="#contenu" className="sr-only focus:not-sr-only focus:absolute focus:z-50 focus:bg-white focus:p-3 focus:font-bold">{t("Aller au contenu", "Skip to content")}</a>
        <PwaSetup signedIn={signedIn} />
        <Suspense fallback={null}><ErrorWatch /></Suspense>
        <NewVersion version={VERSION} />
        <header className="bg-navy pt-[env(safe-area-inset-top)] text-white print:hidden">
          <nav aria-label={t("Menu principal", "Main menu")} className="mx-auto flex max-w-4xl flex-wrap items-center justify-between gap-x-2 gap-y-2 px-4 py-3 text-sm sm:gap-x-4">
            <Link href="/" className="font-extrabold tracking-wide">
              TRANSVIA <span className="text-amber">AFRICA</span>
            </Link>
            <div className="ms-auto flex items-center gap-3">
              {signedIn && <NotificationBell initial={unread} latest={latest} label={t("Notifications", "Notifications")} />}
              <LangMenu lang={lang} label={t("Langue", "Language")} />
            </div>
            <HeaderMenu label={t("Ouvrir le menu", "Open menu")}>
              {signedIn ? (
                <>
                  {SERVICES.map((s) => <Link key={s.key} href={s.href} className="hover:text-amber">{t(s.key === "transports" ? "Transports" : s.fr, s.en)}</Link>)}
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
        <ServiceStripe closed={closed} />
        <main id="contenu" className="mx-auto max-w-4xl px-4 py-6">
          {DONNEES_ESSAI && <p role="note" className="mb-5 rounded-xl bg-amber/20 p-3 text-sm font-semibold print:hidden">{t("Site en test : les compagnies, trajets, lignes et annonces marqués « (essai) » sont fictifs. Aucun paiement n'est réel.", "Test site: companies, trips, lines and listings marked “(essai)” are fictitious. No payment is real.")} {t("Des partenaires fictifs répondent à vos demandes en une ou deux minutes.", "Fictitious partners answer your requests within one or two minutes.")} <Link href="/essai" className="whitespace-nowrap underline">{t("Guide du testeur", "Tester's guide")}</Link> · <ReportLink label={t("Signaler un problème", "Report a problem")} className="whitespace-nowrap underline" /></p>}
          {blocked && <p role="alert" className="mb-5 rounded-xl bg-red-50 p-4 text-sm font-semibold text-red-700">{t("Votre compte est bloqué :", "Your account is blocked:")} {blocked}. {t("Ce qui est déjà engagé va à son terme, mais rien de nouveau n'est possible.", "What is already booked goes ahead, but nothing new is possible.")} <Link href="/aide" className="underline">{t("Écrire à l'équipe", "Write to the team")}</Link></p>}
          {signedIn && <div className="print:hidden"><DocumentAlerts /></div>}
          {children}
        </main>
        <footer className="mx-auto flex max-w-4xl flex-wrap gap-x-5 gap-y-2 border-t border-navy/10 px-4 pb-28 pt-6 text-sm sm:pb-6 print:hidden">
          <Link href="/aide" className="underline">{t("Aide et contact", "Help and contact")}</Link>
          <ReportLink label={t("Signaler un problème", "Report a problem")} className="underline" />
          <Link href="/partenaire" className="underline">{t("Devenir partenaire", "Become a partner")}</Link>
          <Link href="/conditions" className="underline">{t("Conditions d'utilisation", "Terms of use")}</Link>
          <Link href="/confidentialite" className="underline">{t("Confidentialité", "Privacy")}</Link>
          <Link href="/mentions-legales" className="underline">{t("Mentions légales", "Legal notice")}</Link>
          <span className="text-navy/70">{t("Version de test : aucun paiement réel", "Test version: no real payment")}</span>
        </footer>
        <BottomNav label={t("Navigation", "Navigation")} items={signedIn
          ? [["/", "accueil", t("Accueil", "Home")], ["/recherche", "recherche", t("Rechercher", "Search")], ["/voyages", "voyages", t("Voyages", "Trips")], ["/wallet", "wallet", "Wallet"], ["/compte", "compte", t("Compte", "Account")]]
          : [["/", "accueil", t("Accueil", "Home")], ["/recherche", "recherche", t("Rechercher", "Search")], ["/suivi", "suivi", t("Suivi", "Tracking")], ["/auth/login", "compte", t("Connexion", "Sign in")]]} />
        </LangProvider>
      </body>
    </html>
  );
}
