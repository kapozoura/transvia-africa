"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { isBlocked, needsExpiry, type Doc } from "@/lib/documents";
import { toEn } from "@/lib/en";
import { frError } from "@/lib/errors";
import { EXT, lighten } from "@/lib/lighten";
import { dayPlus, fmtDay } from "@/lib/roles";
import { createClient } from "@/lib/supabase/client";

const MAX = 10 * 1024 * 1024;

export default function DocumentUpload({ subject, subjectRef = "", label, doc, locked = false, en = false }: {
  subject: "identite" | "role" | "vehicule"; subjectRef?: string; label: string; doc?: Doc; locked?: boolean; en?: boolean;
}) {
  const tr = (fr: string, e: string) => (en ? e : fr);
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [expires, setExpires] = useState("");
  const dated = needsExpiry(subject, label);
  const today = dayPlus(0);
  const blocked = doc ? isBlocked(doc, today) : false;
  const soon = Boolean(doc?.expires_on && doc.expires_on <= dayPlus(30));

  async function send(file: File) {
    setBusy(true);
    setError("");
    try {
      const supabase = createClient();
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) throw new Error(tr("Session expirée : reconnectez-vous.", "Session expired: sign in again."));
      const blob = await lighten(file);
      const ext = EXT[blob.type];
      if (!ext) throw new Error(tr("Format non accepté : envoyez une photo (JPG, PNG) ou un PDF.", "Format not accepted: send a photo (JPG, PNG) or a PDF."));
      if (blob.size > MAX) throw new Error(tr("Fichier trop lourd : 10 Mo maximum.", "File too large: 10 MB maximum."));
      const path = `${user.id}/${crypto.randomUUID()}.${ext}`;
      const upload = await supabase.storage.from("documents").upload(path, blob, { contentType: blob.type });
      if (upload.error) throw new Error(tr("L'envoi a échoué : vérifiez votre connexion et réessayez.", "Upload failed: check your connection and try again."));
      const { error: refused } = await supabase.rpc("doc_register", { p_subject: subject, p_ref: subjectRef, p_label: label, p_path: path, p_expires: dated ? expires : null });
      if (refused) throw new Error(en ? toEn(frError(refused)) : frError(refused));
      setExpires("");
      router.refresh();
    } catch (e) {
      setError(e instanceof Error ? e.message : tr("L'envoi a échoué : réessayez.", "Upload failed: try again."));
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="flex flex-wrap items-center justify-between gap-2 border-t py-2 text-sm">
      <div><b>{en ? toEn(label) : label}</b>{doc ? <> · <a href={`/documents/${doc.id}`} target="_blank" rel="noreferrer" className="underline">{tr("Voir le fichier", "View the file")}</a></> : tr(" · à ajouter", " · to add")}
        {doc?.expires_on && <span className={blocked ? "block font-semibold text-red-700" : soon ? "block font-semibold text-amber-700" : "block text-navy/70"}>{doc.expires_on < today ? tr("Expiré le", "Expired on") : tr("Valable jusqu'au", "Valid until")} {fmtDay(doc.expires_on)}</span>}
        {doc?.review === "refuse" && <span className="block font-semibold text-red-700">{tr("Refusé :", "Declined:")} {doc.review_reason}</span>}
        {doc?.review === "a_verifier" && <span className="block text-navy/70">{tr("Renouvelé : vérification par Transvia en cours", "Renewed: being checked by Transvia")}</span>}
      </div>
      {!locked && (
        <div className="flex flex-wrap items-end gap-2">
        {dated && (
          <label className="text-xs">{doc ? tr("Nouvelle date de fin", "New end date") : tr("Valable jusqu'au", "Valid until")}
            <input type="date" value={expires} min={today} onChange={(e) => setExpires(e.target.value)} className="mt-1 block rounded border px-2 py-1 text-sm" />
          </label>
        )}
        <label className={`cursor-pointer rounded border border-navy px-3 py-1 font-bold focus-within:ring-2 focus-within:ring-amber ${busy || (dated && !expires) ? "opacity-50" : ""}`}>
          {busy ? tr("Envoi…", "Sending…") : doc ? tr("Remplacer", "Replace") : tr("Ajouter une photo ou un PDF", "Add a photo or a PDF")}
          <input type="file" accept="image/*,application/pdf" disabled={busy || (dated && !expires)} aria-label={en ? toEn(label) : label} className="sr-only"
            onChange={(e) => { const file = e.target.files?.[0]; e.target.value = ""; if (file) void send(file); }} />
        </label>
        </div>
      )}
      {error && <p role="alert" className="w-full font-semibold text-red-700">{error}</p>}
    </div>
  );
}
