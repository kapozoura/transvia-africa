"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { createClient } from "@/lib/supabase/client";

// Arrivée depuis un lien d'e-mail : la session est dans la partie « # » de l'adresse, jamais envoyée au serveur.
export default function EmailLinkPage() {
  const [failed, setFailed] = useState(false);
  const started = useRef(false);
  useEffect(() => {
    if (started.current) return;
    started.current = true;
    const hash = new URLSearchParams(window.location.hash.slice(1));
    // On retire tout de suite les jetons de l'adresse et de l'historique.
    window.history.replaceState(null, "", "/auth/lien");
    const access_token = hash.get("access_token");
    const refresh_token = hash.get("refresh_token");
    const type = hash.get("type");
    if (!access_token || !refresh_token || (type !== "recovery" && type !== "signup")) {
      setFailed(true);
      return;
    }
    createClient().auth.setSession({ access_token, refresh_token }).then(({ error }) => {
      if (error) setFailed(true);
      else window.location.replace(type === "recovery" ? "/auth/nouveau-mot-de-passe" : `/compte?ok=${encodeURIComponent("E-mail confirmé : bienvenue sur Transvia.")}`);
    }).catch(() => setFailed(true));
  }, []);
  return (
    <div className="mx-auto max-w-sm space-y-3 rounded-2xl bg-white p-6 shadow-sm">
      {failed ? (
        <>
          <h1 className="text-xl font-extrabold">Lien expiré ou déjà utilisé</h1>
          <p className="text-sm">Si vous veniez de confirmer votre e-mail, essayez de vous connecter. Pour un mot de passe oublié, demandez un nouveau lien.</p>
          <div className="flex flex-wrap gap-3">
            <Link href="/auth/login" className="rounded bg-navy px-4 py-2 font-bold text-white">Se connecter</Link>
            <Link href="/auth/oubli" className="rounded border border-navy px-4 py-2 font-bold">Nouveau lien</Link>
          </div>
        </>
      ) : <p className="text-sm font-semibold">Vérification du lien…</p>}
    </div>
  );
}
