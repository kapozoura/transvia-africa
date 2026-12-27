"use client";

import { usePathname } from "next/navigation";
import { useEffect, useState } from "react";
import Icon from "@/components/Icon";

// Sur téléphone, les liens sont dans un menu ; sur grand écran, ils restent affichés.
export default function HeaderMenu({ label, children }: { label: string; children: React.ReactNode }) {
  const [open, setOpen] = useState(false);
  const path = usePathname();
  useEffect(() => setOpen(false), [path]);
  return (
    <>
      <button type="button" className="flex items-center rounded p-1 sm:hidden" aria-expanded={open} aria-controls="menu-principal" aria-label={label} onClick={() => setOpen(!open)}><Icon name="menu" /></button>
      <div id="menu-principal" className={`${open ? "grid" : "hidden"} w-full grid-cols-2 gap-x-4 gap-y-3 border-t border-white/20 py-3 text-base sm:flex sm:w-auto sm:flex-wrap sm:items-center sm:gap-y-1 sm:border-0 sm:py-0 sm:text-sm`}>{children}</div>
    </>
  );
}
