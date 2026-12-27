import { getTr } from "@/lib/langue";

// Plan 2+2 : cases à cocher nommées « seat », sans JavaScript.
export default function SeatMap({ seats, taken, chosen = [] }: { seats: number; taken: number[]; chosen?: number[] }) {
  const { tr } = getTr();
  const busy = new Set(taken);
  return (
    <>
      <div className="mx-auto grid w-fit gap-1" style={{ gridTemplateColumns: "repeat(2, 2.6rem) 1.2rem repeat(2, 2.6rem)" }}>
        {Array.from({ length: Math.ceil(seats / 4) }).flatMap((_, r) =>
          [1, 2, null, 3, 4].map((p) => {
            const n = r * 4 + (p ?? 0);
            if (p === null || n > seats) return <span key={`${r}-${p}`} />;
            const window = p === 1 || p === 4;
            return (
              <label key={n} className={busy.has(n) ? "cursor-not-allowed" : "cursor-pointer"}>
                <input type="checkbox" name="seat" value={n} disabled={busy.has(n)} defaultChecked={chosen.includes(n)} aria-label={`${tr("Siège", "Seat")} ${n}${window ? tr(", fenêtre", ", window") : ""}${busy.has(n) ? tr(", déjà réservé", ", already taken") : ""}`} className="peer sr-only" />
                <span className={`flex h-10 items-center justify-center rounded border text-sm font-bold peer-checked:border-navy peer-checked:bg-navy peer-checked:text-white peer-focus-visible:ring-2 peer-focus-visible:ring-navy ${busy.has(n) ? "bg-navy/20 text-navy/40" : `bg-white hover:bg-amber/30 ${window ? "border-amber" : ""}`}`}>{n}</span>
              </label>
            );
          }),
        )}
      </div>
      <p className="mt-2 text-xs text-navy/60">{tr("Contour jaune : siège fenêtre (+500 FCFA). Grisé : déjà réservé.", "Yellow outline: window seat (+500 FCFA). Grey: already taken.")}</p>
    </>
  );
}
