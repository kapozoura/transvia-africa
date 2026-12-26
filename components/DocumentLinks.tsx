import type { Doc } from "@/lib/documents";

// Liste des fichiers à examiner, côté équipe.
export default function DocumentLinks({ docs }: { docs: Doc[] }) {
  if (docs.length === 0) return <p className="text-sm font-semibold text-red-700">Aucun fichier déposé : la validation sera refusée.</p>;
  return (
    <ul className="flex flex-wrap gap-x-4 gap-y-1 text-sm">
      {docs.map((d) => <li key={d.id}><a href={`/documents/${d.id}`} target="_blank" rel="noreferrer" className="font-semibold underline">{d.label}</a></li>)}
    </ul>
  );
}
