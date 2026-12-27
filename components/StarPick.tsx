// Choix de 1 à 5 étoiles, sans JavaScript.
export default function StarPick({ name = "stars", required = true }: { name?: string; required?: boolean }) {
  return (
    <div className="flex flex-wrap gap-2">
      {[1, 2, 3, 4, 5].map((n) => (
        <label key={n} className="cursor-pointer"><input type="radio" name={name} value={n} required={required} className="peer sr-only" /><span className="block rounded border px-3 py-2 font-bold peer-checked:border-navy peer-checked:bg-navy peer-checked:text-white peer-focus-visible:ring-2 peer-focus-visible:ring-amber">{n} ★</span></label>
      ))}
    </div>
  );
}
