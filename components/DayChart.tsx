"use client";

import { useState } from "react";
import { useTr } from "@/components/Langue";

export type Point = { label: string; value: number; note?: string };
const nf = new Intl.NumberFormat("fr-FR");
const short = (n: number) => (Math.abs(n) >= 1e6 ? `${nf.format(Math.round(n / 1e5) / 10)} M` : Math.abs(n) >= 1e4 ? `${nf.format(Math.round(n / 1e3))} k` : nf.format(n));
// Graduations rondes : 1, 2 ou 5 fois une puissance de 10.
function step(span: number) {
  const raw = span / 4 || 1;
  const p = 10 ** Math.floor(Math.log10(raw));
  return Math.max([1, 2, 5, 10].find((m) => m * p >= raw)! * p, 1);
}

export default function DayChart({ title, unit, points }: { title: string; unit: string; points: Point[] }) {
  const { tr } = useTr();
  const [at, setAt] = useState<number | null>(null);
  const W = 720, H = 200, L = 52, B = 22, T = 10;
  const hi = Math.max(0, ...points.map((p) => p.value)), lo = Math.min(0, ...points.map((p) => p.value));
  const s = step(hi - lo);
  const top = Math.max(Math.ceil(hi / s) * s, s), bottom = Math.floor(lo / s) * s;
  const y = (v: number) => T + ((top - v) / (top - bottom)) * (H - T - B);
  const ticks = Array.from({ length: Math.round((top - bottom) / s) + 1 }, (_, i) => bottom + i * s);
  const slot = (W - L) / points.length, w = Math.min(Math.max(slot - 2, 1), 24);
  const every = Math.ceil(points.length / 8);
  const p = at === null ? null : points[at];
  const total = points.reduce((t, x) => t + x.value, 0);
  return (
    <figure className="rounded-xl bg-white p-4 text-sm shadow-sm">
      <figcaption className="flex flex-wrap items-baseline justify-between gap-2"><b>{title}</b><span aria-live="polite">{p ? <>{p.label} : <b>{nf.format(p.value)} {unit}</b>{p.note ? ` · ${p.note}` : ""}</> : <>{tr("Total", "Total")} : <b>{nf.format(total)} {unit}</b></>}</span></figcaption>
      <svg viewBox={`0 0 ${W} ${H}`} className="mt-2 w-full" role="img" aria-label={`${title}, ${tr("total", "total")} ${nf.format(total)} ${unit}. ${tr("Le détail est dans le tableau en dessous.", "Details are in the table below.")}`} onMouseLeave={() => setAt(null)}>
        {ticks.map((t) => <g key={t}><line x1={L} x2={W} y1={y(t)} y2={y(t)} stroke="#12213B" strokeOpacity={t === 0 ? 0.35 : 0.1} /><text x={L - 6} y={y(t) + 4} textAnchor="end" fontSize="11" fill="#12213B" fillOpacity="0.65">{short(t)}</text></g>)}
        {points.map((d, i) => {
          const x = L + i * slot + (slot - w) / 2, up = d.value >= 0, h = Math.abs(y(d.value) - y(0)), r = Math.min(4, w / 2, h), yb = y(0), ye = y(d.value), c = up ? r : -r;
          return (
            <g key={i} onMouseEnter={() => setAt(i)} onClick={() => setAt(i)}>
              <rect x={L + i * slot} y={T} width={slot} height={H - T - B} fill={at === i ? "#12213B" : "transparent"} fillOpacity={at === i ? 0.06 : 0} />
              {h > 0 && <path d={`M${x},${yb}V${ye + c}Q${x},${ye} ${x + r},${ye}H${x + w - r}Q${x + w},${ye} ${x + w},${ye + c}V${yb}Z`} fill="#2A5DA8" />}
              {i % every === 0 && <text x={L + i * slot + slot / 2} y={H - 6} textAnchor="middle" fontSize="11" fill="#12213B" fillOpacity="0.65">{d.label.slice(0, 5)}</text>}
            </g>
          );
        })}
      </svg>
      <details className="mt-1"><summary className="cursor-pointer text-navy/70 underline">{tr("Voir le tableau", "See the table")}</summary>
        <table className="mt-2 w-full"><tbody>{points.filter((d) => d.value !== 0).map((d, i) => <tr key={i} className="border-t"><td className="py-1">{d.label}</td><td className="py-1 text-end tabular-nums">{nf.format(d.value)} {unit}</td><td className="py-1 ps-3 text-navy/70">{d.note}</td></tr>)}</tbody></table>
        {points.every((d) => d.value === 0) && <p className="mt-2 text-navy/70">{tr("Rien sur cette période.", "Nothing over this period.")}</p>}
      </details>
    </figure>
  );
}
