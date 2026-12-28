"use client";

import { useEffect } from "react";
import { useTr } from "@/components/Langue";
import ReportLink from "@/components/ReportLink";
import { outdated } from "@/lib/neuf";
import { reportError } from "@/lib/panne";

export default function ErrorPage({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  const { tr } = useTr();
  // Page d'avant une publication : recharger suffit. Une seule fois, pour ne jamais tourner en rond.
  useEffect(() => {
    reportError("page", error.digest ? `Erreur du serveur n° ${error.digest}` : error.message);
    void outdated().then((old) => {
      const key = "tv-recharge";
      try { if (old && Number(sessionStorage.getItem(key) ?? 0) < Date.now() - 60000) { sessionStorage.setItem(key, String(Date.now())); window.location.reload(); } } catch { /* stockage refusé : le bouton « Réessayer » reste */ }
    });
  }, [error]);
  return (
    <div className="space-y-3 rounded-2xl bg-white p-6 shadow-sm">
      <h1 className="text-2xl font-extrabold">{tr("Un problème est survenu", "Something went wrong")}</h1>
      <p className="text-sm">{tr("La page n'a pas pu s'afficher. Si vous veniez de payer, vérifiez votre Wallet avant de recommencer.", "The page could not be displayed. If you were paying, check your Wallet before trying again.")} {tr("L'équipe est prévenue.", "The team has been told.")}</p>
      <div className="flex flex-wrap items-center gap-4"><button onClick={reset} className="rounded bg-navy px-4 py-2 font-bold text-white" type="button">{tr("Réessayer", "Try again")}</button><ReportLink label={tr("Expliquer ce qui s'est passé", "Explain what happened")} className="font-semibold underline" /></div>
    </div>
  );
}
