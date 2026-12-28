"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";

// Emporte la page où se trouve la personne : elle n'a pas à l'expliquer.
export default function ReportLink({ label, className }: { label: string; className?: string }) {
  const path = usePathname() ?? "/";
  if (path.startsWith("/aide/signaler")) return null;
  return <Link href={`/aide/signaler?page=${encodeURIComponent(path)}`} className={className}>{label}</Link>;
}
