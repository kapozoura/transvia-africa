"use client";

import { useRef, useState } from "react";

const W = 300, H = 120;
// Signature au doigt, facultative. Le tracé part avec le formulaire sous forme de points entiers dans un cadre de 300 × 120.
export default function SignaturePad({ signer, en = false }: { signer: string; en?: boolean }) {
  const tr = (fr: string, e: string) => (en ? e : fr);
  const [open, setOpen] = useState(false);
  const [path, setPath] = useState("");
  const drawing = useRef(false);
  const last = useRef("");
  const point = (e: React.PointerEvent<SVGSVGElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    const x = Math.min(W, Math.max(0, Math.round(((e.clientX - r.left) / r.width) * W))), y = Math.min(H, Math.max(0, Math.round(((e.clientY - r.top) / r.height) * H)));
    return `${x} ${y}`;
  };
  if (!open) return <button type="button" onClick={() => setOpen(true)} className="rounded border border-navy px-3 py-2 font-bold">{tr("Faire signer", "Ask for a signature")}</button>;
  return (
    <div className="w-full max-w-md space-y-2 rounded border p-2">
      <label className="block text-sm font-semibold">{tr("Signé par", "Signed by")}<input name="signer" required minLength={2} maxLength={60} defaultValue={signer} className="mt-1 block w-full rounded border px-2 py-2 font-normal" /></label>
      <input type="hidden" name="signature" value={path} />
      <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={tr("Cadre de signature", "Signature box")} className="w-full cursor-crosshair touch-none select-none rounded border-2 border-dashed border-navy/40 bg-white"
        onPointerDown={(e) => { e.currentTarget.setPointerCapture(e.pointerId); drawing.current = true; const p = point(e); last.current = p; setPath((s) => (s.length < 11000 ? `${s}M${p}` : s)); }}
        onPointerMove={(e) => { if (!drawing.current) return; const p = point(e); if (p === last.current) return; last.current = p; setPath((s) => (s.length < 11900 ? `${s}L${p}` : s)); }}
        onPointerUp={() => { drawing.current = false; }} onPointerCancel={() => { drawing.current = false; }}>
        <path d={path} fill="none" stroke="#12213B" strokeWidth={2.5} strokeLinecap="round" strokeLinejoin="round" />
      </svg>
      <p className="flex gap-4 text-sm">{path ? <button type="button" onClick={() => setPath("")} className="font-semibold underline">{tr("Effacer", "Clear")}</button> : <span>{tr("Signez dans le cadre, avec le doigt.", "Sign in the box with your finger.")}</span>}<button type="button" onClick={() => { setPath(""); setOpen(false); }} className="font-semibold underline">{tr("Sans signature", "No signature")}</button></p>
    </div>
  );
}
