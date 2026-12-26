"use client";

import { useState } from "react";

export default function ShareLink({ path, label }: { path: string; label: string }) {
  const [copied, setCopied] = useState(false);
  const url = () => `${window.location.origin}${path}`;
  const text = () => `Suis mon trajet Transvia (${label}) : ${url()}`;
  return (
    <div className="flex flex-wrap items-center gap-2">
      <button type="button" className="rounded bg-green-600 px-3 py-2 text-sm font-bold text-white" onClick={() => window.open(`https://wa.me/?text=${encodeURIComponent(text())}`, "_blank", "noopener")}>WhatsApp</button>
      <button type="button" className="rounded bg-navy px-3 py-2 text-sm font-bold text-white" onClick={() => { window.location.href = `sms:?body=${encodeURIComponent(text())}`; }}>SMS</button>
      <button type="button" className="rounded border px-3 py-2 text-sm font-bold" onClick={async () => { try { await navigator.clipboard.writeText(url()); setCopied(true); } catch { window.prompt("Copiez ce lien :", url()); } }}>{copied ? "Lien copié" : "Copier le lien"}</button>
      <a href={path} target="_blank" rel="noreferrer" className="text-sm underline">Voir la page</a>
    </div>
  );
}
