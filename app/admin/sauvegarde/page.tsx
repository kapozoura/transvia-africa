import type { Metadata } from "next";
import AdminNav from "@/components/AdminNav";
import BackupPanel from "@/components/BackupPanel";
import { fmtDate } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Sauvegarde — Transvia Africa" };
type State = { last_at: string | null; fresh: boolean; bytes: number; files: number };

export default async function BackupPage() {
  const { data, error } = await createClient().rpc("backup_state");
  const s = data as State | null;
  const days = s?.last_at ? Math.floor((Date.now() - Date.parse(s.last_at)) / 864e5) : null;
  const late = days === null || days >= 7;
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/sauvegarde" error={error?.message} />
      <h1 className="text-2xl font-extrabold">Sauvegarde</h1>
      {s && (
        <>
          <p className={`rounded-xl p-4 text-sm font-semibold ${late ? "bg-red-50 text-red-700" : "bg-green-50 text-green-700"}`}>{s.last_at ? `Dernière sauvegarde : ${fmtDate(s.last_at)}${days ? `, il y a ${days} jour(s)` : ""}.` : "Aucune sauvegarde n'a encore été faite."}{late ? " Faites-en une au moins chaque semaine, et avant chaque grand changement." : ""}</p>
          <BackupPanel fresh={s.fresh} files={s.files} />
        </>
      )}
      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">Ce qu&apos;il faut savoir</h2>
        <ul className="list-disc space-y-1 ps-5">
          <li><b>Dans le fichier :</b> comptes, rôles, réservations, courses, colis, Wallet, messages, journal : toutes les données du site à cet instant.</li>
          <li><b>Pas dans le fichier :</b> les mots de passe et le contenu des photos et documents. Après une restauration, chacun choisit un nouveau mot de passe avec « Mot de passe oublié ».</li>
          <li><b>Ce fichier contient des données privées</b> de tous vos utilisateurs. Gardez-le sur votre ordinateur et une clé USB, ne l&apos;envoyez à personne.</li>
          <li><b>Le mot de passe du fichier ne peut pas être retrouvé.</b> Notez-le sur papier, rangé ailleurs que le fichier.</li>
          <li>Ce bouton ne remplace pas les sauvegardes automatiques de l&apos;offre payante de Supabase : ce qui se passe après votre dernier fichier serait perdu.</li>
        </ul>
      </section>
    </div>
  );
}
