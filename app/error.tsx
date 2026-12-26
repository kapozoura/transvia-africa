"use client";

export default function ErrorPage({ reset }: { error: Error; reset: () => void }) {
  return (
    <div className="space-y-3 rounded-2xl bg-white p-6 shadow-sm">
      <h1 className="text-2xl font-extrabold">Un problème est survenu</h1>
      <p className="text-sm">La page n&apos;a pas pu s&apos;afficher. Si vous veniez de payer, vérifiez votre Wallet avant de recommencer.</p>
      <button onClick={reset} className="rounded bg-navy px-4 py-2 font-bold text-white" type="button">Réessayer</button>
    </div>
  );
}
