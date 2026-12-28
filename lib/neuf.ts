// Une page ouverte avant une publication garde l'ancien site tant qu'on ne la recharge pas.
let mine = "";
export const setVersion = (v: string) => { mine = v; };
export async function outdated(): Promise<boolean> {
  if (!mine) return false;
  const now = await fetch("/api/version", { cache: "no-store", signal: AbortSignal.timeout(8000) }).then((r) => (r.ok ? r.text() : "")).catch(() => "");
  return /^[0-9a-f]{7,12}$/.test(now) && now !== mine;
}
