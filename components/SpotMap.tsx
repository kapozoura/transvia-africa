"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { useTr } from "@/components/Langue";
import { TILES, toPoint, toPx, type Point } from "@/lib/carte";

const ICONS = { voiture: "M11 23v-4l3-6h12l3 6v4h-3v2h-3v-2h-6v2h-3v-2z", autocar: "M12 11h16v15h-2v2h-3v-2h-6v2h-3v-2h-2zM14 13v6h12v-6z", fret: "M9 13h13v11H9zM23 16h5l3 4v4h-8zM12 25h4v2h-4zM24 25h4v2h-4z", coursier: "M12 15l8-4 8 4-8 4zM12 17l7 3.5V29l-7-3.5zM28 17l-7 3.5V29l7-3.5z" };
export type Mark = { at: Point; kind: keyof typeof ICONS | "lieu" };
const MIN = 11, MAX = 18, H = 260;

// Petite carte sans bibliothèque. Le repère reste au milieu et on déplace la carte dessous : plus simple au doigt qu'un repère à viser.
// Sans onMove : carte à regarder, centrée sur le point. marks : repères posés à leur vraie place, au lieu du repère du milieu.
export default function SpotMap({ at, zoom = 15, onMove, label, marks }: { at: Point; zoom?: number; onMove?: (p: Point) => void; label: string; marks?: Mark[] }) {
  const { tr } = useTr();
  const box = useRef<HTMLDivElement>(null);
  const [width, setWidth] = useState(0);
  const [z, setZ] = useState(zoom);
  const [centre, setCentre] = useState(at);
  const [failed, setFailed] = useState(false);
  const live = useRef({ centre, z });
  live.current = { centre, z };
  const drag = useRef<{ x: number; y: number; from: { x: number; y: number } } | null>(null);
  const fingers = useRef(new Map<number, { x: number; y: number }>());
  const pinch = useRef(0);

  useEffect(() => { setZ(zoom); }, [zoom]);
  useEffect(() => { setCentre(at); }, [at.lat, at.lon]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    const el = box.current;
    if (!el) return;
    const size = () => setWidth(el.clientWidth);
    size();
    const watch = new ResizeObserver(size);
    watch.observe(el);
    return () => watch.disconnect();
  }, []);
  const shift = useCallback((dx: number, dy: number, from?: { x: number; y: number }) => {
    const { centre: c, z: k } = live.current, o = from ?? toPx(c, k);
    const p = toPoint(o.x + dx, o.y + dy, k);
    live.current.centre = p;
    setCentre(p);
  }, []);
  const settle = () => onMove?.(live.current.centre);
  const step = (d: number) => setZ((v) => Math.min(MAX, Math.max(MIN, v + d)));

  const px = toPx(centre, z), left = px.x - width / 2, top = px.y - H / 2, tiles = [];
  if (width) for (let x = Math.floor(left / 256); x * 256 < left + width; x++) for (let y = Math.floor(top / 256); y * 256 < top + H; y++) tiles.push([x, y]);
  const spread = () => { const [a, b] = [...fingers.current.values()]; return a && b ? Math.hypot(a.x - b.x, a.y - b.y) : 0; };
  const button = "flex h-11 w-11 items-center justify-center rounded bg-white text-xl font-bold text-navy shadow";
  return (
    <div dir="ltr" className="overflow-hidden rounded border">
      <div ref={box} role={onMove ? "application" : "img"} aria-label={label} tabIndex={onMove ? 0 : undefined} style={{ height: H, touchAction: onMove ? "none" : undefined }} className={`relative select-none overflow-hidden bg-sand ${onMove ? "cursor-grab" : ""}`}
        onPointerDown={onMove && ((e) => {
          if ((e.target as HTMLElement).closest("button")) return;
          e.currentTarget.setPointerCapture(e.pointerId);
          fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
          pinch.current = spread();
          drag.current = fingers.current.size === 1 ? { x: e.clientX, y: e.clientY, from: toPx(live.current.centre, live.current.z) } : null;
        })}
        onPointerMove={onMove && ((e) => {
          if (!fingers.current.has(e.pointerId)) return;
          fingers.current.set(e.pointerId, { x: e.clientX, y: e.clientY });
          if (drag.current) return shift(drag.current.x - e.clientX, drag.current.y - e.clientY, drag.current.from);
          const now = spread();
          if (pinch.current && now > pinch.current * 1.4) { step(1); pinch.current = now; } else if (now && now < pinch.current / 1.4) { step(-1); pinch.current = now; }
        })}
        onPointerUp={onMove && ((e) => { const moved = drag.current && Math.hypot(drag.current.x - e.clientX, drag.current.y - e.clientY) > 2; fingers.current.delete(e.pointerId); drag.current = null; if (moved) settle(); })}
        onPointerCancel={onMove && ((e) => { fingers.current.delete(e.pointerId); drag.current = null; })}
        onKeyDown={onMove && ((e) => {
          const move: Record<string, [number, number]> = { ArrowUp: [0, -40], ArrowDown: [0, 40], ArrowLeft: [-40, 0], ArrowRight: [40, 0] };
          if (move[e.key]) { e.preventDefault(); shift(...move[e.key]); settle(); } else if (e.key === "+") step(1); else if (e.key === "-") step(-1);
        })}>
        {/* eslint-disable-next-line @next/next/no-img-element */}
        {tiles.map(([x, y]) => <img key={`${z}/${x}/${y}`} src={TILES(z, x, y)} alt="" referrerPolicy="origin" width={256} height={256} draggable={false} onError={() => setFailed(true)} onLoad={() => setFailed(false)} style={{ position: "absolute", left: Math.round(x * 256 - left), top: Math.round(y * 256 - top), width: 256, height: 256, maxWidth: "none" }} />)}
        {(marks ?? [{ at: centre, kind: "lieu" as const }]).map((m) => { const o = toPx(m.at, z), pos = { left: o.x - left, top: o.y - top }; return m.kind !== "lieu"
          ? <svg key="v" aria-hidden width="40" height="40" viewBox="0 0 40 40" className="pointer-events-none absolute z-10" style={{ ...pos, transform: "translate(-50%, -50%)" }}><circle cx="20" cy="20" r="18" fill="#F6A61B" stroke="#12213B" strokeWidth="3" /><path d={ICONS[m.kind]} fill="#12213B" fillRule="evenodd" /></svg>
          : <svg key="l" aria-hidden width="36" height="46" viewBox="0 0 36 46" className="pointer-events-none absolute" style={{ ...pos, transform: "translate(-50%, -100%)" }}><path d="M18 45C18 45 34 28 34 17A16 16 0 1 0 2 17C2 28 18 45 18 45Z" fill="#12213B" stroke="#fff" strokeWidth="2" /><circle cx="18" cy="17" r="6" fill="#F6A61B" /></svg>; })}
        <div className="absolute right-2 top-2 space-y-2">
          <button type="button" className={button} aria-label={tr("Agrandir la carte", "Zoom in")} onClick={() => step(1)}>+</button>
          <button type="button" className={button} aria-label={tr("Réduire la carte", "Zoom out")} onClick={() => step(-1)}>−</button>
        </div>
        {failed && <p role="status" className="absolute inset-x-2 top-2 me-14 rounded bg-white/90 p-2 text-xs font-semibold">{tr("La carte ne se charge pas : décrivez le lieu avec un repère.", "The map does not load: describe the place with a landmark.")}</p>}
        <p className="absolute bottom-0 right-0 bg-white/80 px-1 text-[11px] text-navy">© <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer" className="underline">OpenStreetMap contributors</a></p>
      </div>
    </div>
  );
}
