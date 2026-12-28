"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { frError } from "@/lib/errors";
import { rowsOf, seal, unseal, type Backup } from "@/lib/sauvegarde";
import { createClient } from "@/lib/supabase/client";

const field = "mt-1 block w-full rounded border px-3 py-2 font-normal";
const n = (x: number) => x.toLocaleString("fr-FR");
type Say = { ok: boolean; text: string } | null;
const Note = ({ say }: { say: Say }) => (say ? <p role="status" className={`rounded p-3 font-semibold ${say.ok ? "bg-green-50 text-green-700" : "bg-red-50 text-red-700"}`}>{say.text}</p> : null);

// Le mot de passe du fichier reste dans ce navigateur : ni le site ni la base ne le reçoivent.
export default function BackupPanel({ fresh, files }: { fresh: boolean; files: number }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [say, setSay] = useState<Say>(null);
  const [check, setCheck] = useState<Say>(null);
  const [seen, setSeen] = useState<Backup | null>(null);

  async function make(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget, f = new FormData(form), a = String(f.get("a")), b = String(f.get("b"));
    if (a.length < 12) return setSay({ ok: false, text: "Choisissez au moins 12 caractères, par exemple quatre mots sans rapport." });
    if (a !== b) return setSay({ ok: false, text: "Les deux mots de passe sont différents." });
    if (!("CompressionStream" in window)) return setSay({ ok: false, text: "Ce navigateur est trop ancien : utilisez Chrome ou Edge sur un ordinateur." });
    setBusy(true); setSay({ ok: true, text: "Copie en cours, ne fermez pas la page…" });
    try {
      const { data, error } = await createClient().rpc("backup_all");
      if (error) { setSay({ ok: false, text: frError(error) }); return; }
      const backup = data as Backup, blob = await seal(backup, a);
      // On rouvre le fichier avant de le donner : une sauvegarde illisible serait pire que rien.
      const again = await unseal(await blob.arrayBuffer(), a);
      if (JSON.stringify(again) !== JSON.stringify(backup)) throw new Error("relecture");
      const link = document.createElement("a");
      link.href = URL.createObjectURL(blob);
      link.download = `transvia-sauvegarde-${backup.made_at.slice(0, 16).replace(/[T:]/g, "-")}.tvs`;
      link.click();
      setTimeout(() => URL.revokeObjectURL(link.href), 60000);
      form.reset();
      setSay({ ok: true, text: `Fichier créé et relu : ${n(backup.accounts.length)} comptes, ${n(rowsOf(backup))} lignes. Vérifiez qu'il est bien dans vos téléchargements, puis copiez-le ailleurs.` });
      router.refresh();
    } catch {
      setSay({ ok: false, text: "La sauvegarde n'a pas pu être créée : réessayez depuis un ordinateur avec une bonne connexion." });
    } finally { setBusy(false); }
  }
  async function open(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const f = new FormData(e.currentTarget), file = f.get("file");
    if (!(file instanceof File) || file.size === 0) return;
    setBusy(true); setSeen(null); setCheck(null);
    try {
      const b = await unseal(await file.arrayBuffer(), String(f.get("p")));
      setSeen(b); setCheck({ ok: true, text: `Fichier lisible, fait le ${new Date(b.made_at).toLocaleString("fr-FR", { timeZone: "Africa/Abidjan" })} (heure d'Abidjan) : ${n(b.accounts.length)} comptes, ${n(rowsOf(b))} lignes.` });
    } catch (x) { setCheck({ ok: false, text: x instanceof Error ? x.message : "Fichier illisible" }); } finally { setBusy(false); }
  }
  return (
    <>
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Télécharger une sauvegarde</h2>
        {!fresh ? <p className="rounded bg-amber/20 p-3 font-semibold">Par sécurité, déconnectez-vous, reconnectez-vous avec votre mot de passe, puis revenez ici dans les 10 minutes.</p> : (
          <form onSubmit={make} className="space-y-3">
            <p>Choisissez un mot de passe pour ce fichier, différent de celui de votre compte. Il ne quitte pas cet appareil.</p>
            <div className="grid gap-3 font-semibold sm:grid-cols-2">
              <label>Mot de passe du fichier (12 caractères ou plus)<input name="a" type="password" required minLength={12} autoComplete="new-password" className={field} /></label>
              <label>Encore une fois<input name="b" type="password" required minLength={12} autoComplete="new-password" className={field} /></label>
            </div>
            <button type="submit" disabled={busy} className="rounded bg-amber px-4 py-3 font-bold text-navy disabled:opacity-60">Créer et télécharger la sauvegarde</button>
          </form>
        )}
        <Note say={say} />
        {files > 0 && <p className="text-xs text-navy/70">{n(files)} photo(s) et document(s) sont sur le site : leur liste est dans le fichier, pas leur contenu.</p>}
      </section>
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Vérifier un fichier</h2>
        <p>Ouvre un fichier de sauvegarde pour voir s&apos;il est lisible. Rien n&apos;est envoyé ni modifié.</p>
        <form onSubmit={open} className="flex flex-wrap items-end gap-3 font-semibold">
          <label className="min-w-0 max-w-full">Fichier .tvs<input name="file" type="file" required className="mt-1 block w-full font-normal" /></label>
          <label>Mot de passe du fichier<input name="p" type="password" required autoComplete="off" className={field} /></label>
          <button type="submit" disabled={busy} className="rounded bg-navy px-4 py-2 font-bold text-white disabled:opacity-60">Vérifier</button>
        </form>
        <Note say={check} />
        {seen && <details><summary className="cursor-pointer font-semibold underline">Détail par table</summary><ul className="mt-2 columns-2 text-xs">{Object.entries(seen.tables).filter(([, r]) => r.length > 0).map(([t, r]) => <li key={t}>{t} : {n(r.length)}</li>)}</ul></details>}
      </section>
    </>
  );
}
