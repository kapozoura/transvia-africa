import Link from "next/link";

const PAGES = [["/admin", "Validations"], ["/admin/securite", "Sécurité"], ["/admin/fret", "Litiges Fret"], ["/admin/utilisateurs", "Utilisateurs"], ["/admin/messages", "Messages"], ["/admin/journal", "Journal"]];

export default function AdminNav({ current }: { current: string }) {
  return (
    <nav aria-label="Administration" className="flex flex-wrap gap-2 text-sm font-semibold">
      {PAGES.map(([href, label]) => <Link key={href} href={href} aria-current={href === current ? "page" : undefined} className={`rounded px-3 py-2 ${href === current ? "bg-navy text-white" : "bg-white shadow-sm"}`}>{label}</Link>)}
    </nav>
  );
}
