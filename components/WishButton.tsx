import Link from "next/link";
import { saveWish } from "@/app/prevenez-moi/actions";
import { getT } from "@/lib/i18n";

// Rien trouvé : la personne laisse sa recherche et sera prévenue. Sans compte, elle passe d'abord par la connexion et retrouve sa recherche.
export default function WishButton({ from, to, day, end, signedIn = true }: { from: string; to?: string; day?: string | null; end?: string; signedIn?: boolean }) {
  const t = getT();
  const fields: Record<string, string> = to ? { type: "trajet", de: from, a: to, ...(day ? { jour: day } : {}) } : { type: "location", de: from, jour: day ?? "", fin: end ?? "" };
  const look = "inline-block rounded bg-amber px-4 py-2 font-bold text-navy", label = t("Prévenez-moi", "Notify me");
  return (
    <div className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
      <p className="font-bold">{to ? t("Soyez prévenu dès qu'un départ est proposé", "Get told as soon as a departure is offered") : t("Soyez prévenu dès qu'un véhicule est libre", "Get told as soon as a vehicle is available")}</p>
      <p className="text-navy/70">{to ? t("Autocar ou covoiturage : gratuit, sans engagement, et vous arrêtez quand vous voulez.", "Coach or carpool: free, no commitment, and you can stop at any time.") : t("Gratuit, sans engagement, et vous arrêtez quand vous voulez.", "Free, no commitment, and you can stop at any time.")}</p>
      {signedIn ? <form action={saveWish}>{Object.entries(fields).map(([k, v]) => <input key={k} type="hidden" name={k} value={v} />)}<button className={look} type="submit">{label}</button></form>
        : <Link href={`/prevenez-moi?${new URLSearchParams(fields)}`} className={look}>{label}</Link>}
    </div>
  );
}
