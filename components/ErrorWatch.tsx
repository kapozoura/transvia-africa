"use client";

import { usePathname, useSearchParams } from "next/navigation";
import { useEffect } from "react";
import { reportError } from "@/lib/panne";

// Note toute seule ce qui casse, sans rien demander à la personne.
export default function ErrorWatch() {
  const path = usePathname(), error = useSearchParams().get("error") ?? "";
  useEffect(() => { if (error.startsWith("Un problème technique")) reportError("action", "Un formulaire a répondu : problème technique"); }, [path, error]);
  useEffect(() => {
    const crash = (e: ErrorEvent) => reportError("script", e.message, `${e.filename} ${e.error?.stack ?? ""}`);
    const lost = (e: PromiseRejectionEvent) => reportError("script", String(e.reason?.message ?? e.reason ?? ""), String(e.reason?.stack ?? ""));
    window.addEventListener("error", crash);
    window.addEventListener("unhandledrejection", lost);
    return () => { window.removeEventListener("error", crash); window.removeEventListener("unhandledrejection", lost); };
  }, []);
  return null;
}
