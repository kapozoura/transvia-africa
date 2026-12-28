import Link from "next/link";
import Icon, { ServiceBadge } from "@/components/Icon";
import InstallApp from "@/components/InstallApp";
import SearchForm from "@/components/SearchForm";
import TripRow from "@/components/TripRow";
import { getT } from "@/lib/i18n";
import { configured } from "@/lib/roles";
import { SERVICES } from "@/lib/services";
import { createClient } from "@/lib/supabase/server";
import type { MyTrip } from "@/lib/voyages";

export const dynamic = "force-dynamic";

export default async function Home() {
  const t = getT();
  const supabase = configured() ? createClient() : null;
  const user = supabase ? (await supabase.auth.getUser()).data.user : null;
  const next = user ? (((await supabase!.rpc("vis_my")).data ?? []) as MyTrip[]).filter((x) => x.state === "en_cours").slice(0, 3) : [];
  const more: [string, string, string, string][] = [
    ["/entreprise", "entreprise", t("Entreprise", "Business"), t("Faire voyager et expédier vos collaborateurs", "Travel and shipping for your team")],
    ["/avantages", "avantages", t("Mes avantages", "Rewards"), t("Points, parrainage et codes promo", "Points, referrals and promo codes")],
    ["/partenaire", "compte", t("Devenir partenaire", "Become a partner"), t("Compagnie, chauffeur, coursier, loueur : gagnez avec Transvia", "Company, driver, courier, owner: earn with Transvia")],
    ["/suivi", "suivi", t("Suivi", "Tracking"), t("Suivre un colis ou un fret avec son code", "Track a parcel or freight with its code")],
  ];
  return (
    <div className="space-y-6">
      <section className="space-y-4 rounded-2xl bg-navy p-5 text-white sm:p-8">
        <h1 className="text-3xl font-extrabold">{t("Voyagez l'Afrique autrement", "Travel Africa differently")}</h1>
        <p className="text-white/80">{t("Autocar, covoiturage, VTC, colis, fret, location et transports publics, avec un seul compte et un seul Wallet.", "Coach, carpool, city rides, parcels, freight, car rental and public transport, with one account and one Wallet.")}</p>
        <SearchForm />
        <div className="flex flex-wrap gap-x-4 gap-y-2 text-sm font-semibold"><Link href="/recherche?type=vtc" className="underline">{t("Course à Abidjan", "Ride in Abidjan")}</Link><Link href="/recherche?type=envoi" className="underline">{t("Prix d'un envoi", "Shipping prices")}</Link><Link href="/recherche?type=location" className="underline">{t("Louer un véhicule", "Rent a vehicle")}</Link></div>
      </section>
      {!configured() && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">
          Base de données non configurée : renseignez NEXT_PUBLIC_SUPABASE_URL et NEXT_PUBLIC_SUPABASE_ANON_KEY (voir README) pour activer les comptes.
        </p>
      )}
      {next.length > 0 && <section className="space-y-3"><div className="flex items-center justify-between"><h2 className="font-bold">{t("Mes prochains voyages", "My next trips")}</h2><Link href="/voyages" className="text-sm font-semibold underline">{t("Tout voir", "See all")}</Link></div>{next.map((x) => <TripRow key={x.service + x.id} x={x} />)}</section>}
      {!user && <div className="flex flex-wrap gap-3"><Link href="/auth/signup" className="rounded bg-amber px-4 py-2 font-bold text-navy">{t("Créer mon compte", "Create my account")}</Link><Link href="/auth/login" className="rounded border border-navy/30 px-4 py-2 font-semibold">{t("Se connecter", "Sign in")}</Link></div>}
      <section className="space-y-3">
        <h2 className="font-bold">{t("Services", "Services")}</h2>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          {SERVICES.map((s) => (
            <Link key={s.key} href={s.href} className="rounded-xl bg-white p-4 shadow-sm hover:ring-2 hover:ring-amber">
              <ServiceBadge name={s.key} color={s.color} size={44} />
              <p className="mt-2 font-bold">{t(s.fr, s.en)}</p>
              <p className="mt-1 text-sm text-navy/70">{t(s.textFr, s.textEn)}</p>
            </Link>
          ))}
        </div>
      </section>
      <section className="grid gap-3 sm:grid-cols-2">
        {more.map(([href, icon, label, text]) => <Link key={href} href={href} className="flex items-start gap-3 rounded-xl bg-white p-4 shadow-sm hover:ring-2 hover:ring-amber"><Icon name={icon} /><span><span className="block font-bold">{label}</span><span className="block text-sm text-navy/70">{text}</span></span></Link>)}
      </section>
      <InstallApp />
      <section className="grid gap-3 sm:grid-cols-3">
        {[
          [t("Un seul compte", "One account"), t("Une identité vérifiée une seule fois, valable pour tous les services.", "Your identity is checked once, for every service.")],
          [t("Des rôles à la demande", "Roles on request"), t("Conducteur, chauffeur, loueur, opérateur… activés sur le même compte après validation Transvia.", "Driver, owner, operator… added to the same account once Transvia approves them.")],
          [t("Un seul Wallet", "One Wallet"), t("Un portefeuille unique pour payer, être payé et suivre chaque mouvement.", "One place to pay, get paid and follow every movement.")],
        ].map(([title, d]) => (
          <div key={title} className="rounded-xl bg-white p-4 shadow-sm">
            <p className="font-bold">{title}</p>
            <p className="mt-1 text-sm text-navy/70">{d}</p>
          </div>
        ))}
      </section>
    </div>
  );
}
