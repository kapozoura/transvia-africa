"use client";

import { useState } from "react";
import { useTr } from "@/components/Langue";
import { EXT, lighten } from "@/lib/lighten";
import { createClient } from "@/lib/supabase/client";

// Capture d'écran jointe à un signalement, rangée dans l'espace privé de la personne.
export default function ShotAdd() {
  const { tr } = useTr();
  const [busy, setBusy] = useState(false);
  const [path, setPath] = useState("");
  const [error, setError] = useState("");
  async function send(file: File) {
    setBusy(true); setError("");
    try {
      const supabase = createClient();
      const { data: { user } } = await supabase.auth.getUser();
      const blob = await lighten(file, 1600), ext = EXT[blob.type];
      if (!user || !ext || ext === "pdf") throw new Error();
      const name = `${user.id}/${crypto.randomUUID()}.${ext}`;
      if ((await supabase.storage.from("documents").upload(name, blob, { contentType: blob.type })).error) throw new Error();
      setPath(name);
    } catch { setError(tr("La capture n'est pas partie. Vous pouvez envoyer le message sans elle.", "The screenshot did not go through. You can send the message without it.")); }
    finally { setBusy(false); }
  }
  return (
    <div className="text-sm">
      <input type="hidden" name="shot" value={path} />
      <label className={`inline-block cursor-pointer rounded border border-navy px-3 py-2 font-bold focus-within:ring-2 focus-within:ring-amber ${busy ? "opacity-50" : ""}`}>
        {busy ? tr("Envoi…", "Sending…") : path ? tr("Changer la capture", "Change the screenshot") : tr("Ajouter une capture d'écran", "Add a screenshot")}
        <input type="file" accept="image/*" disabled={busy} className="sr-only" onChange={(e) => { const f = e.target.files?.[0]; e.target.value = ""; if (f) void send(f); }} />
      </label>
      {path && <span role="status" className="ms-3 font-semibold text-green-700">✓ {tr("Capture ajoutée", "Screenshot added")}</span>}
      {error && <p role="alert" className="mt-1 font-semibold text-red-700">{error}</p>}
    </div>
  );
}
