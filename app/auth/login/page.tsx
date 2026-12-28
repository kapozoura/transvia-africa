import Link from "next/link";
import { getT } from "@/lib/i18n";
import { signIn } from "@/app/auth/actions";

export default function LoginPage({ searchParams }: { searchParams: { error?: string; ok?: string; next?: string } }) {
  const t = getT();
  return (
    <div className="mx-auto max-w-sm rounded-2xl bg-white p-6 shadow-sm">
      <h1 className="text-xl font-extrabold">{t("Connexion", "Sign in")}</h1>
      {searchParams.error && <p className="mt-3 rounded bg-red-50 p-2 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      {searchParams.ok && <p className="mt-3 rounded bg-green-50 p-2 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      <form action={signIn} className="mt-4 space-y-3">
        <input type="hidden" name="next" value={searchParams.next ?? "/compte"} />
        <input name="email" type="email" required aria-label="E-mail" placeholder="E-mail" className="w-full rounded border px-3 py-2" />
        <input name="password" type="password" required aria-label={t("Mot de passe", "Password")} placeholder={t("Mot de passe", "Password")} className="w-full rounded border px-3 py-2" />
        <button className="w-full rounded bg-navy py-2 font-bold text-white" type="submit">{t("Se connecter", "Sign in")}</button>
      </form>
      <p className="mt-4 text-sm"><Link href="/auth/oubli" className="font-bold underline">{t("Mot de passe oublié ?", "Forgot your password?")}</Link></p>
      <p className="mt-2 text-sm">{t("Pas encore de compte ?", "No account yet?")} <Link href={searchParams.next && searchParams.next !== "/compte" ? `/auth/signup?next=${encodeURIComponent(searchParams.next)}` : "/auth/signup"} className="font-bold underline">{t("Créer un compte", "Create an account")}</Link></p>
    </div>
  );
}
