// Guillemets doublés, et apostrophe devant un texte que le tableur prendrait pour une formule.
export const cell = (v: string) => `"${(/^[=+\-@\t]/.test(v) ? `'${v}` : v).replace(/"/g, '""')}"`;
export const csvHeaders = (name: string) => ({ "Content-Type": "text/csv; charset=utf-8", "Content-Disposition": `attachment; filename="${name}"`, "Cache-Control": "private, no-store" });
// "2026-12" donne le premier et le dernier jour du mois ; null si le mois est invalide.
export function monthRange(month: string): { from: string; to: string } | null {
  if (!/^20\d\d-(0[1-9]|1[0-2])$/.test(month)) return null;
  const [y, m] = month.split("-").map(Number);
  return { from: `${month}-01`, to: new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10) };
}
