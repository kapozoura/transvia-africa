"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { toEn } from "@/lib/en";
import { frError } from "@/lib/errors";
import { EXT, lighten } from "@/lib/lighten";
import { COLIS_PLACE_LABELS, FRET_PHOTO_LABELS } from "@/lib/roles";
import { createClient } from "@/lib/supabase/client";

export type Photo = { id: string; place: string; created_at: string };

// Colis et Fret restent séparés : chacun a son espace de stockage et ses fonctions.
const SERVICES = {
  colis: { rpc: "colis_photo_add", arg: "p_parcel", param: "colis", labels: COLIS_PLACE_LABELS, name: "Photo du colis" },
  fret: { rpc: "fret_photo_add", arg: "p_mission", param: "mission", labels: FRET_PHOTO_LABELS, name: "Photo de la marchandise" },
};

export default function ColisPhotos({ parcelId, photos, service = "colis", en = false }: { parcelId: string; photos: Photo[]; service?: "colis" | "fret"; en?: boolean }) {
  const tr = (fr: string, e: string) => (en ? e : fr);
  const tx = (text: string) => (en ? toEn(text) : text);
  const S = SERVICES[service];
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  async function send(file: File) {
    setBusy(true);
    setError("");
    try {
      const blob = await lighten(file, 1600);
      const ext = EXT[blob.type];
      if (!ext || ext === "pdf") throw new Error(tr("Envoyez une photo (JPG ou PNG).", "Please choose a photo (JPG or PNG)."));
      if (blob.size > 5 * 1024 * 1024) throw new Error(tr("Photo trop lourde : 5 Mo maximum.", "Photo too large: 5 MB maximum."));
      const supabase = createClient();
      const path = `${parcelId}/${crypto.randomUUID()}.${ext}`;
      const upload = await supabase.storage.from(service).upload(path, blob, { contentType: blob.type });
      if (upload.error) throw new Error(tr("L'envoi a échoué : vérifiez votre connexion (12 photos maximum).", "Upload failed: check your connection (12 photos maximum)."));
      const { error: refused } = await supabase.rpc(S.rpc, { [S.arg]: parcelId, p_path: path });
      if (refused) throw new Error(tx(frError(refused)));
      router.refresh();
    } catch (e) {
      setError(e instanceof Error ? e.message : tr("L'envoi a échoué : réessayez.", "Upload failed: try again."));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="flex flex-wrap items-center gap-2 text-sm">
      {photos.map((p, i) => <a key={p.id} href={`/${service}/photo/${p.id}?${S.param}=${parcelId}`} target="_blank" rel="noreferrer" className="underline">Photo {i + 1} ({tx(S.labels[p.place])})</a>)}
      <label className={`cursor-pointer rounded border border-navy px-3 py-1 font-bold focus-within:ring-2 focus-within:ring-amber ${busy ? "opacity-50" : ""}`}>
        {busy ? tr("Envoi…", "Sending…") : tr("Ajouter une photo", "Add a photo")}
        <input type="file" accept="image/*" capture="environment" disabled={busy} aria-label={en ? "Photo" : S.name} className="sr-only" onChange={(e) => { const file = e.target.files?.[0]; e.target.value = ""; if (file) void send(file); }} />
      </label>
      {error && <p role="alert" className="w-full font-semibold text-red-700">{tx(error)}</p>}
    </div>
  );
}
