"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef, useTransition } from "react";

type Link = { saveData?: boolean; effectiveType?: string };

// Met la page à jour toute seule. Rien ne part quand la page est cachée ou que la mise à jour précédente n'est pas finie ;
// sur une connexion lente, on attend trois fois plus longtemps pour ne pas gaspiller le forfait.
export default function AutoRefresh({ seconds = 8 }: { seconds?: number }) {
  const router = useRouter();
  const [pending, start] = useTransition();
  const busy = useRef(false);
  useEffect(() => { busy.current = pending; }, [pending]);
  useEffect(() => {
    const link = (navigator as Navigator & { connection?: Link }).connection;
    const slow = Boolean(link?.saveData) || /2g|3g/.test(link?.effectiveType ?? "");
    let last = Date.now();
    const go = () => {
      if (document.hidden || busy.current) return;
      last = Date.now();
      start(() => router.refresh());
    };
    const every = seconds * 1000 * (slow ? 3 : 1);
    const timer = setInterval(go, every);
    const back = () => { if (!document.hidden && Date.now() - last >= every) go(); };
    document.addEventListener("visibilitychange", back);
    return () => { clearInterval(timer); document.removeEventListener("visibilitychange", back); };
  }, [router, seconds]);
  return null;
}
