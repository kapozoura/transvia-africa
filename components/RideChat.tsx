import Link from "next/link";
import { getTr } from "@/lib/langue";

export type Talk = { ride_id: string; as_driver: boolean; open: boolean; unread: number; messages: number };
// Lien vers la conversation d'une course, avec le nombre de messages non lus.
export default function RideChat({ t }: { t?: Talk }) {
  const { tr } = getTr();
  if (!t || (!t.open && t.messages === 0)) return null;
  return <Link href={`/vtc/messages/${t.ride_id}`} className="inline-block rounded border border-navy px-3 py-2 text-sm font-bold">{t.as_driver ? tr("Écrire au passager", "Message the passenger") : tr("Écrire au chauffeur", "Message the driver")}{t.unread > 0 && <span className="ms-2 rounded-full bg-red-600 px-2 py-0.5 text-xs text-white">{t.unread}</span>}</Link>;
}
