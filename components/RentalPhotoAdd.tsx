"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { useTr } from "@/components/Langue";
import { frError } from "@/lib/errors";
import { EXT, lighten } from "@/lib/lighten";
import { createClient } from "@/lib/supabase/client";

export default function RentalPhotoAdd({ target, step }: { target: string; step?: string }) {
  const { tr } = useTr();
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  async function send(files: File[]) {
    setBusy(true);
    setError("");
    try {
      const supabase = createClient();
      for (const file of files) {
        const blob = await lighten(file, 1600);
        const ext = EXT[blob.type];
        if (!ext || ext === "pdf") throw new Error(tr("Envoyez une photo (JPG ou PNG).", "Please choose a photo (JPG or PNG)."));
        if (blob.size > 5 * 1024 * 1024) throw new Error(tr("Photo trop lourde : 5 Mo maximum.", "Photo too large: 5 MB maximum."));
        const path = `${target}/${crypto.randomUUID()}.${ext}`;
        const upload = await supabase.storage.from("location").upload(path, blob, { contentType: blob.type });
        if (upload.error) throw new Error(tr("L'envoi a échoué : vérifiez votre connexion, ou le nombre maximum de photos est atteint.", "Upload failed: check your connection, or the photo limit is reached."));
        const { error: refused } = await supabase.rpc("rental_photo_add", { p_ref: target, p_path: path, p_step: step ?? null });
        if (refused) throw new Error(frError(refused));
      }
    } catch (e) {
      setError(e instanceof Error ? e.message : tr("L'envoi a échoué : réessayez.", "Upload failed: try again."));
    } finally {
      setBusy(false);
      router.refresh();
    }
  }

  return (
    <div>
      <label className={`inline-block cursor-pointer rounded border border-navy px-3 py-2 font-bold focus-within:ring-2 focus-within:ring-amber ${busy ? "opacity-50" : ""}`}>
        {busy ? tr("Envoi…", "Sending…") : tr("Ajouter des photos", "Add photos")}
        <input type="file" accept="image/*" multiple disabled={busy} className="sr-only" onChange={(e) => { const files = Array.from(e.target.files ?? []); e.target.value = ""; if (files.length) void send(files); }} />
      </label>
      {error && <p role="alert" className="mt-1 font-semibold text-red-700">{error}</p>}
    </div>
  );
}
