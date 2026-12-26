import type { ReactNode } from "react";

export const Todo = ({ children }: { children: ReactNode }) => <mark className="bg-amber/30 px-1">[{children}]</mark>;

export function LegalSection({ title, children }: { title: string; children: ReactNode }) {
  return <section className="space-y-2"><h2 className="text-lg font-bold">{title}</h2>{children}</section>;
}

export default function LegalPage({ title, children }: { title: string; children: ReactNode }) {
  return (
    <article className="space-y-5 rounded-2xl bg-white p-6 leading-relaxed shadow-sm [&_li]:ml-5 [&_li]:list-disc [&_ul]:space-y-1">
      <h1 className="text-2xl font-extrabold">{title}</h1>
      <p role="note" className="rounded bg-amber/20 p-3 text-sm font-semibold">Projet de texte du 26 décembre 2026, pas encore validé par un juriste. Le site est en version de test : aucun paiement réel n&apos;est encaissé. Les passages surlignés restent à compléter.</p>
      {children}
    </article>
  );
}
