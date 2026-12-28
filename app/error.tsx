"use client";

import { useEffect } from "react";
import { useTr } from "@/components/Langue";
import ReportLink from "@/components/ReportLink";
import { reportError } from "@/lib/panne";

export default function ErrorPage({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  const { tr } = useTr();
  useEffect(() => { reportError("page", error.digest ? `Erreur du serveur n° ${error.digest}` : error.message); }, [error]);
  return (
    <div className="space-y-3 rounded-2xl bg-white p-6 shadow-sm">
      <h1 className="text-2xl font-extrabold">{tr("Un problème est survenu", "Something went wrong")}</h1>
      <p className="text-sm">{tr("La page n'a pas pu s'afficher. Si vous veniez de payer, vérifiez votre Wallet avant de recommencer.", "The page could not be displayed. If you were paying, check your Wallet before trying again.")} {tr("L'équipe est prévenue.", "The team has been told.")}</p>
      <div className="flex flex-wrap items-center gap-4"><button onClick={reset} className="rounded bg-navy px-4 py-2 font-bold text-white" type="button">{tr("Réessayer", "Try again")}</button><ReportLink label={tr("Expliquer ce qui s'est passé", "Explain what happened")} className="font-semibold underline" /></div>
    </div>
  );
}
