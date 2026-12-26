import { setNewPassword } from "@/app/auth/actions";

export const dynamic = "force-dynamic";

export default function NewPasswordPage({ searchParams }: { searchParams: { error?: string } }) {
  return (
    <div className="mx-auto max-w-sm rounded-2xl bg-white p-6 shadow-sm">
      <h1 className="text-xl font-extrabold">Choisir un nouveau mot de passe</h1>
      {searchParams.error && <p className="mt-3 rounded bg-red-50 p-2 text-sm font-semibold text-red-700">{searchParams.error}</p>}
      <form action={setNewPassword} className="mt-4 space-y-3">
        <input name="password" type="password" required minLength={8} autoComplete="new-password" placeholder="Nouveau mot de passe (8 caractères min.)" aria-label="Nouveau mot de passe" className="w-full rounded border px-3 py-2" />
        <input name="confirm" type="password" required minLength={8} autoComplete="new-password" placeholder="Répétez le mot de passe" aria-label="Répétez le mot de passe" className="w-full rounded border px-3 py-2" />
        <button className="w-full rounded bg-amber py-2 font-bold text-navy" type="submit">Enregistrer</button>
      </form>
    </div>
  );
}
