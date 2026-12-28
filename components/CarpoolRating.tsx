import { getTr } from "@/lib/langue";
import { rateCarpool } from "@/app/securite/actions";

export default function CarpoolRating({ booking, given, label, from }: { booking: string; given?: number; label: string; from: "reservations" | "conducteur" }) {
  const { tr } = getTr();
  if (given) return <p className="mt-1 text-sm">{tr("Votre note :", "Your rating:")} {given} ★</p>;
  return (
    <form action={rateCarpool} className="mt-2 flex w-full flex-wrap items-center gap-2 text-sm">
      <input type="hidden" name="booking" value={booking} /><input type="hidden" name="from" value={from} />
      <select name="stars" defaultValue="5" aria-label={label} className="rounded border px-2 py-1">{[5, 4, 3, 2, 1].map((n) => <option key={n} value={n}>{n} ★</option>)}</select>
      <input name="comment" maxLength={300} aria-label={tr("Commentaire", "Comment")} placeholder={tr("Commentaire (facultatif)", "Comment (optional)")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" />
      <button className="rounded bg-navy px-3 py-1 font-bold text-white" type="submit">{label}</button>
    </form>
  );
}
