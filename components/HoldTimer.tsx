"use client";

import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { useTr } from "@/components/Langue";

// Temps restant avant que les sièges soient rendus à la vente.
export default function HoldTimer({ until }: { until: string }) {
  const { tr } = useTr();
  const router = useRouter();
  const [left, setLeft] = useState<number | null>(null);
  useEffect(() => {
    const tick = () => {
      const s = Math.max(0, Math.ceil((Date.parse(until) - Date.now()) / 1000));
      setLeft(s);
      if (s === 0) { clearInterval(timer); router.refresh(); }
    };
    const timer = setInterval(tick, 1000);
    tick();
    return () => clearInterval(timer);
  }, [until, router]);
  if (left === null) return <p className="text-sm">{tr("Gardés 10 minutes", "Held for 10 minutes")}</p>;
  const time = `${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}`;
  return <p className="text-sm" role="timer">{left === 0 ? tr("Délai passé : choisissez de nouveau vos sièges.", "Time is up: choose your seats again.") : <>{tr("Gardés encore ", "Held for ")}<b>{time}</b></>}</p>;
}
