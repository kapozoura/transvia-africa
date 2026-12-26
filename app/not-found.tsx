import Link from "next/link";

export default function NotFound() {
  return (
    <div className="space-y-3 rounded-2xl bg-white p-6 shadow-sm">
      <h1 className="text-2xl font-extrabold">Page introuvable</h1>
      <p className="text-sm">Cette adresse n&apos;existe pas ou n&apos;est plus disponible.</p>
      <Link href="/" className="inline-block rounded bg-navy px-4 py-2 font-bold text-white">Retour à l&apos;accueil</Link>
    </div>
  );
}
