"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { frError } from "@/lib/errors";
import { createClient } from "@/lib/supabase/client";

const EXT: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "application/pdf": "pdf" };
const MAX = 10 * 1024 * 1024;

// Allège les photos de téléphone (connexions lentes) ; si l'image ne se lit pas, on garde le fichier d'origine.
async function lighten(file: File): Promise<Blob> {
  if (file.type === "application/pdf") return file;
  try {
    const image = await createImageBitmap(file);
    const scale = Math.min(1, 2000 / Math.max(image.width, image.height));
    const canvas = document.createElement("canvas");
    canvas.width = Math.round(image.width * scale);
    canvas.height = Math.round(image.height * scale);
    const context = canvas.getContext("2d");
    if (!context) return file;
    context.fillStyle = "#fff";
    context.fillRect(0, 0, canvas.width, canvas.height);
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.85));
    return blob && (blob.size < file.size || !EXT[file.type]) ? blob : file;
  } catch {
    return file;
  }
}

export default function DocumentUpload({ subject, subjectRef = "", label, doc, locked = false }: {
  subject: "identite" | "role" | "vehicule"; subjectRef?: string; label: string; doc?: { id: string; created_at: string }; locked?: boolean;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  async function send(file: File) {
    setBusy(true);
    setError("");
    try {
      const supabase = createClient();
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) throw new Error("Session expirée : reconnectez-vous.");
      const blob = await lighten(file);
      const ext = EXT[blob.type];
      if (!ext) throw new Error("Format non accepté : envoyez une photo (JPG, PNG) ou un PDF.");
      if (blob.size > MAX) throw new Error("Fichier trop lourd : 10 Mo maximum.");
      const path = `${user.id}/${crypto.randomUUID()}.${ext}`;
      const upload = await supabase.storage.from("documents").upload(path, blob, { contentType: blob.type });
      if (upload.error) throw new Error("L'envoi a échoué : vérifiez votre connexion et réessayez.");
      const { error: refused } = await supabase.rpc("doc_register", { p_subject: subject, p_ref: subjectRef, p_label: label, p_path: path });
      if (refused) throw new Error(frError(refused));
      router.refresh();
    } catch (e) {
      setError(e instanceof Error ? e.message : "L'envoi a échoué : réessayez.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="flex flex-wrap items-center justify-between gap-2 border-t py-2 text-sm">
      <span><b>{label}</b>{doc ? <> · <a href={`/documents/${doc.id}`} target="_blank" rel="noreferrer" className="underline">Voir le fichier</a></> : " · à ajouter"}</span>
      {!locked && (
        <label className={`cursor-pointer rounded border border-navy px-3 py-1 font-bold focus-within:ring-2 focus-within:ring-amber ${busy ? "opacity-50" : ""}`}>
          {busy ? "Envoi…" : doc ? "Remplacer" : "Ajouter une photo ou un PDF"}
          <input type="file" accept="image/*,application/pdf" disabled={busy} aria-label={label} className="sr-only"
            onChange={(e) => { const file = e.target.files?.[0]; e.target.value = ""; if (file) void send(file); }} />
        </label>
      )}
      {error && <p role="alert" className="w-full font-semibold text-red-700">{error}</p>}
    </div>
  );
}
