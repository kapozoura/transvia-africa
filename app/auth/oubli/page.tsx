import Link from "next/link";
import { askPasswordReset } from "@/app/auth/actions";

export default function ForgotPage({ searchParams }: { searchParams: { error?: string } }) {
  return (
    <div className="mx-auto max-w-sm rounded-2xl bg-white p-6 shadow-sm">
      <h1 className="text-xl font-extrabold">Mot de passe oublié</h1>
      <p className="mt-1 text-sm text-navy/70">Indiquez l&apos;e-mail de votre compte : vous recevrez un lien pour en choisir un nouveau.</p>
      {searchParams.error && <p className="mt-3 rounded bg-red-50 p-2 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      <form action={askPasswordReset} className="mt-4 space-y-3">
        <input name="email" type="email" required autoComplete="email" placeholder="E-mail" aria-label="E-mail" className="w-full rounded border px-3 py-2" />
        <button className="w-full rounded bg-navy py-2 font-bold text-white" type="submit">Recevoir le lien</button>
      </form>
      <p className="mt-4 text-sm"><Link href="/auth/login" className="font-bold underline">Retour à la connexion</Link></p>
    </div>
  );
}
