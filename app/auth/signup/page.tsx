import Link from "next/link";
import { cookies } from "next/headers";
import { safeNext } from "@/lib/errors";
import { getT } from "@/lib/i18n";
import { signUp } from "@/app/auth/actions";

export default function SignupPage({ searchParams }: { searchParams: { error?: string; next?: string } }) {
  const t = getT(), next = safeNext(searchParams.next, "");
  return (
    <div className="mx-auto max-w-sm rounded-2xl bg-white p-6 shadow-sm">
      <h1 className="text-xl font-extrabold">{t("Créer mon compte unique", "Create my account")}</h1>
      <p className="mt-1 text-sm text-navy/70">{t("Un seul compte pour tous les services Transvia. Les rôles (conducteur, loueur…) s'ajoutent ensuite.", "One account for every Transvia service. Roles (driver, owner…) can be added later.")}</p>
      {searchParams.error && <p className="mt-3 rounded bg-red-50 p-2 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      <form action={signUp} className="mt-4 space-y-3">
        {next && <input type="hidden" name="next" value={next} />}
        <input name="full_name" required aria-label={t("Nom complet", "Full name")} placeholder={t("Nom complet", "Full name")} className="w-full rounded border px-3 py-2" />
        <input name="phone" aria-label={t("Téléphone", "Phone")} placeholder={t("Téléphone (+225…)", "Phone (+225…)")} className="w-full rounded border px-3 py-2" />
        <input name="city" aria-label={t("Ville", "City")} placeholder={t("Ville", "City")} className="w-full rounded border px-3 py-2" />
        <input name="email" type="email" required aria-label="E-mail" placeholder="E-mail" className="w-full rounded border px-3 py-2" />
        <input name="password" type="password" required minLength={8} aria-label={t("Mot de passe", "Password")} placeholder={t("Mot de passe (8 caractères min.)", "Password (8 characters min.)")} className="w-full rounded border px-3 py-2" />
        <input name="ref" maxLength={13} defaultValue={cookies().get("tv_ref")?.value ?? ""} aria-label={t("Code de parrainage", "Referral code")} placeholder={t("Code de parrainage (facultatif)", "Referral code (optional)")} className="w-full rounded border px-3 py-2" />
        <label className="block text-sm"><input type="checkbox" name="terms" required className="me-2" />{t("J'accepte les", "I accept the")} <Link href="/conditions" target="_blank" className="underline">{t("conditions d'utilisation", "terms of use")}</Link> {t("et j'ai lu la", "and have read the")} <Link href="/confidentialite" target="_blank" className="underline">{t("politique de confidentialité", "privacy policy")}</Link>.</label>
        <button className="w-full rounded bg-amber py-2 font-bold text-navy" type="submit">{t("Créer mon compte", "Create my account")}</button>
      </form>
      <p className="mt-4 text-sm">{t("Déjà inscrit ?", "Already registered?")} <Link href={next ? `/auth/login?next=${encodeURIComponent(next)}` : "/auth/login"} className="font-bold underline">{t("Se connecter", "Sign in")}</Link></p>
    </div>
  );
}
