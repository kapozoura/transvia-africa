"use client";

export type FavChoice = { id: string; label: string; values: Record<string, string> };

// Remplit les champs du même formulaire avec un favori. Sans favori enregistré, rien ne s'affiche.
export default function FavPick({ items, label }: { items: FavChoice[]; label: string }) {
  if (items.length === 0) return null;
  return (
    <select aria-label={label} defaultValue="" className="max-w-full rounded border bg-sand px-2 py-2 text-sm font-semibold" onChange={(e) => {
      const chosen = items.find((x) => x.id === e.target.value);
      const form = e.target.form;
      if (!chosen || !form) return;
      for (const [name, value] of Object.entries(chosen.values)) {
        const field = form.elements.namedItem(name);
        if (field instanceof HTMLInputElement || field instanceof HTMLSelectElement) field.value = value;
      }
    }}>
      <option value="">★ {label}</option>
      {items.map((x) => <option key={x.id} value={x.id}>{x.label}</option>)}
    </select>
  );
}
