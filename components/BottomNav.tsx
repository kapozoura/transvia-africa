"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import Icon from "@/components/Icon";

// Barre du bas, sur téléphone seulement.
export default function BottomNav({ items, label }: { items: [string, string, string][]; label: string }) {
  const path = usePathname();
  const active = items.find(([href]) => (href === "/" ? path === "/" : path === href || path.startsWith(`${href}/`)))?.[0];
  return (
    <nav aria-label={label} className="fixed inset-x-0 bottom-0 z-40 border-t border-navy/10 bg-white pb-[env(safe-area-inset-bottom)] sm:hidden print:hidden">
      <div className="flex">
        {items.map(([href, icon, text]) => (
          <Link key={href} href={href} aria-current={active === href ? "page" : undefined} className={`flex min-w-0 flex-1 flex-col items-center gap-0.5 py-2 text-[11px] font-semibold ${active === href ? "text-navy" : "text-navy/60"}`}>
            <span className={`rounded-full px-4 py-0.5 ${active === href ? "bg-amber" : ""}`}><Icon name={icon} size={22} /></span><span className="max-w-full truncate px-1">{text}</span>
          </Link>
        ))}
      </div>
    </nav>
  );
}
