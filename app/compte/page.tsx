import { getTr } from "@/lib/langue";
import Link from "next/link";
import DocumentUpload from "@/components/DocumentUpload";
import { DOC_COLUMNS, ID_BACK, ID_FRONT, findDoc, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import { ROLE_LABELS, ROLE_STATUS_LABELS } from "@/lib/roles";
import { requestRole, setPromo, submitIdentity, updateProfile } from "./actions";

export const dynamic = "force-dynamic";

export default async function ComptePage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const [{ data: profile }, { data: identity }, { data: roles }, { data: catalog }, { data: docRows }] = await Promise.all([
    supabase.from("profiles").select("full_name, phone, city, id_verified, staff_role, promo_ok").eq("id", user!.id).single(),
    supabase.from("identity_checks").select("doc_type, status, reason").eq("profile_id", user!.id).maybeSingle(),
    supabase.from("profile_roles").select("role, status, reason").eq("profile_id", user!.id),
    supabase.from("role_catalog").select("role, required_docs").order("sort_order"),
    supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).is("replaced_at", null),
  ]);
  const docs = (docRows ?? []) as Doc[];
  const front = findDoc(docs, "identite", "", ID_FRONT);
  const mine = new Map((roles ?? []).map((r) => [r.role as string, r]));

  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Mon compte unique", "My single account")}</h1>
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}

      <section className="rounded-xl bg-white p-4 shadow-sm">
        <p className="font-bold">{profile?.full_name}</p>
        <p className="text-sm text-navy/70">{[profile?.phone, profile?.city, user?.email].filter(Boolean).join(" · ")}</p>
        {profile?.staff_role && <p className="mt-1 text-xs font-bold text-amber">{tr("Équipe Transvia :", "Transvia team:")} {profile.staff_role}</p>}
        <details className="mt-3 text-sm">
          <summary className="cursor-pointer font-semibold underline">{tr("Modifier mes informations", "Edit my details")}</summary>
          <form action={updateProfile} className="mt-2 grid gap-2 sm:grid-cols-3">
            {profile?.id_verified ? <p>{tr("Nom complet", "Full name")} : <b>{profile.full_name}</b><span className="block text-xs">{tr("Votre identité est vérifiée : pour changer de nom, écrivez à l'équipe depuis la page Aide.", "Your identity is checked: to change your name, write to the team from the Help page.")}</span></p> : <label>{tr("Nom complet", "Full name")}<input name="full_name" required minLength={2} defaultValue={profile?.full_name ?? ""} className="mt-1 block w-full rounded border px-3 py-2" /></label>}
            <label>{tr("Téléphone", "Phone")}<input name="phone" type="tel" defaultValue={profile?.phone ?? ""} className="mt-1 block w-full rounded border px-3 py-2" /></label>
            <label>{tr("Ville", "City")}<input name="city" defaultValue={profile?.city ?? ""} className="mt-1 block w-full rounded border px-3 py-2" /></label>
            <button className="rounded bg-navy px-4 py-2 font-bold text-white sm:col-span-3" type="submit">{tr("Enregistrer", "Save")}</button>
          </form>
        </details>
        <form action={setPromo} className="mt-3 flex flex-wrap items-center gap-2 text-sm"><span>{tr("Offres et nouveautés Transvia :", "Transvia offers and news:")} <b>{profile?.promo_ok ? tr("acceptées", "accepted") : tr("refusées", "declined")}</b></span><button name="promo" value={profile?.promo_ok ? "non" : "oui"} className="font-semibold underline">{profile?.promo_ok ? tr("Ne plus en recevoir", "Stop receiving them") : tr("En recevoir", "Receive them")}</button></form>
        <p className="mt-2 text-sm"><Link href="/compte/securite" className="font-semibold underline">{tr("Code PIN et appareils", "PIN and devices")}</Link> · <Link href="/favoris" className="font-semibold underline">{tr("Mes favoris", "My favourites")}</Link> · <Link href="/avantages" className="font-semibold underline">{tr("Mes avantages", "My rewards")}</Link> · <Link href="/entreprise" className="font-semibold underline">{tr("Compte entreprise", "Company account")}</Link> · <Link href="/idees" className="font-semibold underline">{tr("Boîte à idées", "Ideas box")}</Link></p>
      </section>

      <section className="rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Identité", "Identity")}</h2>
        {profile?.id_verified ? (
          <p className="mt-1 text-sm font-semibold text-green-700">{tr("Identité vérifiée (une seule fois pour tous vos rôles).", "Identity checked (once for all your roles).")}</p>
        ) : identity && identity.status !== "refuse" ? (
          <p className="mt-1 text-sm">{tr("Pièce", "Document")} {identity.doc_type} {tr("envoyée — en attente de validation.", "sent, waiting for approval.")}</p>
        ) : (
          <>
            {identity?.status === "refuse" && <p className="mt-1 text-sm font-semibold text-red-700">{tr("Refusée :", "Declined:")} {identity.reason}</p>}
            <p className="mt-1 text-sm">{tr("Ajoutez une photo nette de votre pièce, puis indiquez son numéro. Seule l'équipe qui valide les comptes peut la voir.", "Add a clear photo of your ID, then enter its number. Only the team that approves accounts can see it.")}</p>
            <div className="mt-2">
              <DocumentUpload subject="identite" label={ID_FRONT} doc={front} />
              <DocumentUpload subject="identite" label={ID_BACK} doc={findDoc(docs, "identite", "", ID_BACK)} />
            </div>
            <form action={submitIdentity} className="mt-2 flex flex-wrap gap-2">
              <select name="doc_type" className="rounded border px-2 py-2">
                <option value="CNI">{tr("CNI", "National ID card")}</option>
                <option value="Passeport">{tr("Passeport", "Passport")}</option>
                <option value="Attestation d'identité">{tr("Attestation d'identité", "Identity certificate")}</option>
              </select>
              <input name="doc_number" required minLength={5} placeholder={tr("Numéro de la pièce", "Document number")} className="rounded border px-3 py-2" />
              <button disabled={!front} className="rounded bg-navy px-4 py-2 font-bold text-white disabled:opacity-40" type="submit">{tr("Envoyer", "Send")}</button>
              {!front && <span className="self-center text-xs text-navy/70">{tr("Ajoutez d'abord le recto.", "Add the front side first.")}</span>}
            </form>
          </>
        )}
      </section>

      <section className="space-y-3">
        <h2 className="font-bold">{tr("Mes rôles", "My roles")}</h2>
        <Link href="/partenaire" className="block rounded-xl bg-amber/20 p-4 text-sm font-semibold underline">{tr("Travailler avec Transvia : suivre les étapes une par une", "Work with Transvia: follow the steps one by one")}</Link>
        {(catalog ?? []).map((c) => {
          const r = mine.get(c.role as string);
          const canAsk = !r || r.status === "refuse";
          return (
            <div key={c.role} className="rounded-xl bg-white p-4 shadow-sm">
              <div className="flex items-center justify-between">
                <p className="font-semibold">{tx(ROLE_LABELS[c.role as string]) ?? c.role}</p>
                {r && <span className="text-xs font-bold">{tx(ROLE_STATUS_LABELS[r.status as string])}</span>}
              </div>
              {r?.reason && <p className="mt-1 text-xs text-red-700">{tr("Motif :", "Reason:")} {r.reason}</p>}
              <details className="mt-2">
                <summary className="cursor-pointer text-sm font-semibold underline">{canAsk ? tr("Demander ce rôle", "Ask for this role") : tr("Mes pièces", "My documents")}</summary>
                {(c.required_docs as string[]).map((d) => (
                  <DocumentUpload key={d} subject="role" subjectRef={c.role as string} label={d} doc={findDoc(docs, "role", c.role as string, d)} locked={r?.status === "suspendu"} />
                ))}
                {canAsk && (
                  <form action={requestRole} className="mt-2">
                    <input type="hidden" name="role" value={c.role as string} />
                    <button disabled={(c.required_docs as string[]).some((d) => !findDoc(docs, "role", c.role as string, d))} className="rounded bg-amber px-3 py-1 text-sm font-bold text-navy disabled:opacity-40" type="submit">{tr("Envoyer ma demande", "Send my request")}</button>
                    {(c.required_docs as string[]).some((d) => !findDoc(docs, "role", c.role as string, d)) && <span className="ms-2 text-xs text-navy/70">{tr("Ajoutez d'abord toutes les pièces.", "Add all the documents first.")}</span>}
                  </form>
                )}
              </details>
            </div>
          );
        })}
      </section>
    </div>
  );
}
