"use client";

import { usePathname } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { useTr } from "@/components/Langue";
import { outdated, setVersion } from "@/lib/neuf";

const EVERY = 15 * 60000, AWAY = 5 * 60000;

// Propose de recharger quand le site a changé. Recharge seul au retour après 5 minutes d'absence, jamais si un formulaire est commencé.
export default function NewVersion({ version }: { version: string }) {
  const { tr } = useTr();
  const path = usePathname();
  const [old, setOld] = useState(false);
  const typed = useRef(false), left = useRef(0);
  useEffect(() => { typed.current = false; }, [path]);
  useEffect(() => {
    if (!version) return;
    setVersion(version);
    let stopped = false;
    const look = async (back: boolean) => {
      if (!(await outdated()) || stopped) return;
      if (back && !typed.current) window.location.reload(); else setOld(true);
    };
    const input = () => { typed.current = true; };
    const turn = () => {
      if (document.hidden) { left.current = Date.now(); return; }
      const away = left.current ? Date.now() - left.current : 0; left.current = 0;
      if (away > AWAY) void look(true);
    };
    const timer = setInterval(() => { if (!document.hidden) void look(false); }, EVERY);
    document.addEventListener("input", input); document.addEventListener("visibilitychange", turn);
    return () => { stopped = true; clearInterval(timer); document.removeEventListener("input", input); document.removeEventListener("visibilitychange", turn); };
  }, [version]);
  if (!old) return null;
  return (
    <div role="status" className="flex flex-wrap items-center justify-center gap-x-4 gap-y-2 bg-amber px-4 py-2 text-sm font-semibold text-navy print:hidden">
      <span>{tr("Transvia a été mis à jour.", "Transvia has been updated.")}</span>
      <button type="button" onClick={() => window.location.reload()} className="rounded bg-navy px-4 py-2 font-bold text-white">{tr("Actualiser la page", "Refresh the page")}</button>
    </div>
  );
}
