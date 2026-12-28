import Link from "next/link";
import AdminNav from "@/components/AdminNav";
import DocumentLinks from "@/components/DocumentLinks";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { createClient } from "@/lib/supabase/server";
import { CLAIM_FAULTS, CLAIM_PARTIES } from "@/lib/colis";
import { nombre, COLIS_PLACE_LABELS, RENTAL_KIND_LABELS, ROLE_LABELS, TP_MODE_LABELS, dayPlus, fcfa, fmtDay } from "@/lib/roles";
import Signature, { type Signed } from "@/components/Signature";
import RentalPhotos, { type RentalPhoto } from "@/components/RentalPhotos";
import { approveCarpoolVehicle, decideWomen, decideRelay, decideDocument, decideTransportLine, decideRentalDispute, decideRentalVehicle, approveTruck, decideClaim, approveVtcVehicle, approveVehicle, decideIdentity, decideRole } from "./actions";

export const dynamic = "force-dynamic";

export default async function AdminPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const results = await Promise.all([
    supabase.from("identity_checks").select("profile_id, doc_type, doc_number, submitted_at, profiles!profile_id(full_name)").eq("status", "en_attente"),
    supabase.from("profile_roles").select("profile_id, role, documents, requested_at, profiles!profile_id(full_name, id_verified)").eq("status", "en_attente"),
    supabase.from("bus_vehicles").select("id, plate, model, seats, bus_companies(name, owner_id)").eq("approved", false),
    supabase.from("vtc_vehicles").select("id, owner_id, plate, model, category").eq("approved", false),
    supabase.from("colis_claims").select("id, kind, description, parcel_id, colis_parcels(ref, declared_value_fcfa)").eq("status", "ouverte"),
    supabase.from("fret_trucks").select("id, owner_id, plate, model, truck_type, payload_kg").eq("approved", false),
    supabase.from("rental_vehicles").select("id, owner_id, plate, model, kind, city, area, price_day_fcfa, deposit_fcfa, professional, profiles(full_name)").eq("status", "en_validation").order("created_at"),
    supabase.from("rental_bookings").select("id, ref, owner_id, dispute_by, dispute_note, rental_fcfa, deposit_fcfa, start_date, end_date, start_km, start_note, rental_vehicles(model, plate)").eq("status", "litige").order("updated_at"),
    supabase.from("tp_lines").select("id, code, mode, first_time, last_time, frequency_min, fare_fcfa, tp_operators(name), tp_stops(seq, name, zone, offset_min)").eq("status", "en_validation").order("created_at"),
    supabase.from("colis_relays").select("id, name, city, zone, address, hours, phone").eq("status", "en_validation").order("created_at"),
    supabase.from("carpool_vehicles").select("id, owner_id, plate, model, color, year, seats").eq("approved", false).eq("active", true).order("created_at"),
    supabase.from("carpool_women").select("profile_id, requested_at, profiles(full_name)").eq("status", "en_attente").order("requested_at"),
  ]);
  const [{ data: ids }, { data: roles }, { data: vehicles }, { data: vtcVehicles }, { data: claims }, { data: trucks }, { data: rentals }, { data: disputes }, { data: tpLines }, { data: relays }, { data: carpoolCars }, { data: women }] = results;
  const partyRows = ((await supabase.rpc("colis_claim_parties", { p_claims: (claims ?? []).map((k) => k.id) })).data ?? []) as { claim_id: string; party: string; name: string; profile_id: string; got_fcfa: number; body: string | null }[];
  const parties = (id: string) => partyRows.filter((x) => x.claim_id === id);
  const claimPhotos = new Map(await Promise.all((claims ?? []).map(async (k) => [k.id as string, ((await supabase.rpc("colis_photo_list", { p_parcel: k.parcel_id })).data ?? []) as { id: string; place: string }[]] as const)));
  const { data: signedRows } = await supabase.rpc("colis_signature_list", { p_parcels: (claims ?? []).map((k) => k.parcel_id) });
  const signed = new Map(((signedRows ?? []) as Signed[]).map((x) => [x.parcel_id, x]));
  const { data: photoRows } = await supabase.rpc("rental_photo_list", { p_refs: [...(rentals ?? []), ...(disputes ?? [])].map((x) => x.id) });
  const rentalPhotos = (ref: string, place?: string) => ((photoRows ?? []) as RentalPhoto[]).filter((p) => p.ref === ref && (!place || p.place === place));
  // Fichiers des seuls dossiers en attente.
  const people = [...(ids ?? []), ...(roles ?? []), ...(women ?? [])].map((x) => x.profile_id as string);
  const cars = [...(vehicles ?? []), ...(carpoolCars ?? []), ...(vtcVehicles ?? []), ...(trucks ?? []), ...(rentals ?? [])].map((x) => x.id as string);
  const [messages, alerts, reports, fretClaims] = await Promise.all([
    supabase.from("support_tickets").select("id", { count: "exact", head: true }).eq("status", "ouverte"),
    supabase.from("sec_sos").select("id", { count: "exact", head: true }).eq("status", "ouverte"),
    supabase.from("sec_incidents").select("id", { count: "exact", head: true }).eq("status", "ouvert"),
    supabase.from("fret_claims").select("id", { count: "exact", head: true }).eq("status", "ouvert"),
  ]);
  const [renewed, expiring, personDocs, carDocs] = await Promise.all([
    supabase.from("documents").select("id, subject, subject_ref, label, expires_on, profiles(full_name)").eq("review", "a_verifier").is("replaced_at", null).order("created_at"),
    supabase.from("documents").select("id, subject, subject_ref, label, expires_on, profiles(full_name, phone)").lte("expires_on", dayPlus(30)).is("replaced_at", null).order("expires_on").limit(100),
    people.length ? supabase.from("documents").select(DOC_COLUMNS).in("owner_id", people).in("subject", ["identite", "role"]).is("replaced_at", null) : null,
    cars.length ? supabase.from("documents").select(DOC_COLUMNS).eq("subject", "vehicule").in("subject_ref", cars).is("replaced_at", null) : null,
  ]);
  const docs = [...(personDocs?.data ?? []), ...(carDocs?.data ?? [])] as Doc[];
  const ofPerson = (owner: string, subject: string, ref: string) => docs.filter((d) => d.owner_id === owner && d.subject === subject && d.subject_ref === ref);
  const ofCar = (id: string) => docs.filter((d) => d.subject === "vehicule" && d.subject_ref === id);
  // Une liste vide et une liste en échec ne doivent jamais se ressembler.
  const failed = [...results, messages, alerts, reports, fretClaims, renewed, expiring, personDocs, carDocs].flatMap((r) => (r?.error ? [r.error.message] : []));
  const name = (p: unknown) => (Array.isArray(p) ? p[0]?.full_name : (p as { full_name?: string } | null)?.full_name) ?? "—";

  return (
    <div className="space-y-5">
      <AdminNav current="/admin" />
      <h1 className="text-2xl font-extrabold">Administration — validations</h1>
      {((alerts.count ?? 0) > 0 || (reports.count ?? 0) > 0) && <Link href="/admin/securite" className="block rounded-xl bg-red-50 p-4 font-semibold text-red-700">{alerts.count ?? 0} alerte(s) SOS et {reports.count ?? 0} signalement(s) à traiter</Link>}
      {(fretClaims.count ?? 0) > 0 && <Link href="/admin/fret" className="block rounded-xl bg-white p-4 font-semibold shadow-sm">Litiges Fret : {fretClaims.count} à traiter</Link>}
      {(messages.count ?? 0) > 0 && <Link href="/admin/messages" className="block rounded-xl bg-white p-4 font-semibold shadow-sm">Messages des utilisateurs : {messages.count} à traiter</Link>}
      {searchParams.ok && <p className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{searchParams.ok}</p>}
      {searchParams.error && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{searchParams.error}</p>}

      {failed.length > 0 && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">Certaines listes n&apos;ont pas pu être chargées : {failed.join(" · ")}</p>}

      <section className="space-y-2">
        <h2 className="font-bold">Identités à vérifier ({ids?.length ?? 0})</h2>
        {(ids ?? []).map((i) => (
          <form key={i.profile_id} action={decideIdentity} className="rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="profile" value={i.profile_id} />
            <p className="font-semibold"><Link href={`/admin/dossier/${i.profile_id}`} className="underline">{name(i.profiles)}</Link> — {i.doc_type} {i.doc_number}</p>
            <DocumentLinks docs={ofPerson(i.profile_id, "identite", "")} />
            <input name="reason" aria-label="Motif du refus" placeholder="Motif (obligatoire en cas de refus)" className="mt-2 w-full rounded border px-2 py-1 text-sm" />
            <div className="mt-2 flex gap-2">
              <button name="decision" value="verifie" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Valider</button>
              <button name="decision" value="refuse" className="rounded bg-red-600 px-3 py-1 text-sm font-bold text-white">Refuser</button>
            </div>
          </form>
        ))}
      </section>

      <section className="space-y-2">
        <h2 className="font-bold">Demandes de rôle ({roles?.length ?? 0})</h2>
        {(roles ?? []).map((r) => (
          <form key={r.profile_id + r.role} action={decideRole} className="rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="profile" value={r.profile_id} />
            <input type="hidden" name="role" value={r.role} />
            <p className="font-semibold"><Link href={`/admin/dossier/${r.profile_id}`} className="underline">{name(r.profiles)}</Link> — {ROLE_LABELS[r.role] ?? r.role}</p>
            <DocumentLinks docs={ofPerson(r.profile_id, "role", r.role)} />
            <input name="reason" aria-label="Motif du refus" placeholder="Motif (obligatoire en cas de refus)" className="mt-2 w-full rounded border px-2 py-1 text-sm" />
            <div className="mt-2 flex gap-2">
              <button name="decision" value="actif" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Activer</button>
              <button name="decision" value="refuse" className="rounded bg-red-600 px-3 py-1 text-sm font-bold text-white">Refuser</button>
            </div>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Documents renouvelés à vérifier ({renewed.data?.length ?? 0})</h2>
        {(renewed.data ?? []).map((d) => (
          <form key={d.id} action={decideDocument} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="document" value={d.id} />
            <p className="font-semibold">{name(d.profiles)} — {d.subject === "role" ? ROLE_LABELS[d.subject_ref] ?? d.subject_ref : "véhicule"}</p>
            <p className="text-sm"><a href={`/documents/${d.id}`} target="_blank" rel="noreferrer" className="font-semibold underline">{d.label}</a>{d.expires_on ? `, valable jusqu'au ${fmtDay(d.expires_on)}` : ""}</p>
            <input name="reason" aria-label="Motif du refus" placeholder="Motif (obligatoire en cas de refus)" className="w-full rounded border px-2 py-1 text-sm" />
            <div className="flex gap-2">
              <button name="decision" value="accept" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Accepter</button>
              <button name="decision" value="reject" className="rounded bg-red-600 px-3 py-1 text-sm font-bold text-white">Refuser et bloquer</button>
            </div>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Documents expirés ou expirant sous 30 jours ({expiring.data?.length ?? 0})</h2>
        {(expiring.data ?? []).length > 0 && (
          <ul className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
            {(expiring.data ?? []).map((d) => (
              <li key={d.id}><b>{name(d.profiles)}</b> — {d.label}{d.subject === "role" ? ` (${ROLE_LABELS[d.subject_ref] ?? d.subject_ref})` : " (véhicule)"} : <span className={(d.expires_on as string) < dayPlus(0) ? "font-semibold text-red-700" : ""}>{fmtDay(d.expires_on as string)}</span></li>
            ))}
          </ul>
        )}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Autocars à approuver ({vehicles?.length ?? 0})</h2>
        {(vehicles ?? []).map((v) => (
          <form key={v.id} action={approveVehicle} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="vehicle" value={v.id} />
            <p className="font-semibold">{v.plate} — {v.model} ({v.seats} places) — {(Array.isArray(v.bus_companies) ? v.bus_companies[0]?.name : (v.bus_companies as { name?: string } | null)?.name) ?? "—"} · <Link href={`/admin/dossier/${((Array.isArray(v.bus_companies) ? v.bus_companies[0] : v.bus_companies) as { owner_id: string }).owner_id}`} className="underline">Fiche</Link></p>
            <DocumentLinks docs={ofCar(v.id)} />
            <button name="approve" value="yes" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Approuver</button>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Véhicules VTC à approuver ({vtcVehicles?.length ?? 0})</h2>
        {(vtcVehicles ?? []).map((v) => (
          <form key={v.id} action={approveVtcVehicle} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="vehicle" value={v.id} />
            <p className="font-semibold">{v.plate} — {v.model} ({v.category}) · <Link href={`/admin/dossier/${v.owner_id}`} className="underline">Fiche</Link></p>
            <DocumentLinks docs={ofCar(v.id)} />
            <button name="approve" value="yes" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Approuver</button>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Véhicules de covoiturage à approuver ({carpoolCars?.length ?? 0})</h2>
        {(carpoolCars ?? []).map((v) => (
          <form key={v.id} action={approveCarpoolVehicle} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="vehicle" value={v.id} />
            <p className="font-semibold">{v.plate} — {v.model}, {v.color}, {v.year} ({v.seats} places) · <Link href={`/admin/dossier/${v.owner_id}`} className="underline">Fiche</Link></p>
            <DocumentLinks docs={ofCar(v.id)} />
            <button className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white" type="submit">Approuver</button>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Accès « entre femmes » à vérifier ({women?.length ?? 0})</h2>
        {(women ?? []).map((w) => (
          <form key={w.profile_id} action={decideWomen} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <input type="hidden" name="profile" value={w.profile_id} />
            <p className="font-semibold">{((Array.isArray(w.profiles) ? w.profiles[0] : w.profiles) as { full_name: string } | null)?.full_name}</p>
            <DocumentLinks docs={ofPerson(w.profile_id, "identite", "")} />
            <span className="flex gap-2"><button name="decision" value="ok" className="rounded bg-green-700 px-3 py-1 font-bold text-white">Accorder</button><button name="decision" value="no" className="rounded bg-red-600 px-3 py-1 font-bold text-white">Refuser</button></span>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Points relais à valider ({relays?.length ?? 0})</h2>
        {(relays ?? []).map((r) => (
          <form key={r.id} action={decideRelay} className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
            <input type="hidden" name="relay" value={r.id} />
            <p><b>{r.name}</b> · {r.address}, {r.zone}, {r.city} · {r.hours} · <a href={`tel:${r.phone}`} className="underline">{r.phone}</a></p>
            <div className="flex flex-wrap gap-2">
              <input name="reason" maxLength={300} aria-label="Motif du refus" placeholder="Motif (obligatoire pour un refus)" className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" />
              <button name="decision" value="ok" className="rounded bg-green-700 px-3 py-1 font-bold text-white">Valider</button><button name="decision" value="no" className="rounded bg-red-600 px-3 py-1 font-bold text-white">Refuser</button>
            </div>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Réclamations Colis ({claims?.length ?? 0})</h2>
        {(claims ?? []).map((k) => {
          const p = (Array.isArray(k.colis_parcels) ? k.colis_parcels[0] : k.colis_parcels) as { ref: string; declared_value_fcfa: number } | null;
          return (
            <form key={k.id} action={decideClaim} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
              <input type="hidden" name="claim" value={k.id} />
              <p className="font-semibold">{p?.ref} — {k.kind} (valeur déclarée {fcfa(p?.declared_value_fcfa)})</p>
              <p className="text-sm">{k.description}</p>
              {signed.has(k.parcel_id) && <Signature s={signed.get(k.parcel_id)!} />}
              <p className="flex flex-wrap gap-3 text-sm"><Link href={`/suivi?ref=${p?.ref}`} className="underline">Parcours du colis</Link>{(claimPhotos.get(k.id) ?? []).map((f, i) => <a key={f.id} href={`/colis/photo/${f.id}?colis=${k.parcel_id}`} target="_blank" rel="noreferrer" className="underline">Photo {i + 1} ({COLIS_PLACE_LABELS[f.place]})</a>)}</p>
              {parties(k.id).map((x) => <p key={x.profile_id + x.party} className="rounded bg-sand p-2 text-sm"><b>{CLAIM_PARTIES[x.party]} {x.name}</b> · reçu pour ce colis : {fcfa(x.got_fcfa)}<br />{x.body ? `« ${x.body} »` : "Pas encore de réponse."}</p>)}
              <div className="flex flex-wrap items-center gap-2 text-sm">
                <select name="fault" required aria-label="Responsable" defaultValue="" className="rounded border px-2 py-1"><option value="" disabled>Qui est responsable ?</option>{parties(k.id).map((x) => <option key={x.profile_id + x.party} value={`${x.party}:${x.profile_id}`}>{CLAIM_PARTIES[x.party]} {x.name}</option>)}{["transvia", "expediteur", "aucun"].map((x) => <option key={x} value={x}>{CLAIM_FAULTS[x]}</option>)}</select>
                <label><input type="checkbox" name="charge" className="mr-1" />Reprendre sur le Wallet du responsable, au plus ce qu&apos;il a reçu pour ce colis. Le reste est à la charge de Transvia.</label>
              </div>
              <div className="flex flex-wrap gap-2">
                <input name="amount" aria-label="Indemnité en FCFA" type="number" min={1} placeholder="Indemnité (FCFA)" className="w-40 rounded border px-2 py-1" />
                <input name="note" aria-label="Motif de la décision" required placeholder="Motif de la décision" className="min-w-0 flex-1 basis-52 rounded border px-2 py-1" />
                <button name="decision" value="accept" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Indemniser</button>
                <button name="decision" value="reject" className="rounded border border-red-600 px-3 py-1 text-sm font-bold text-red-700">Rejeter</button>
              </div>
            </form>
          );
        })}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Camions Fret à approuver ({trucks?.length ?? 0})</h2>
        {(trucks ?? []).map((t) => (
          <form key={t.id} action={approveTruck} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="truck" value={t.id} />
            <p className="font-semibold">{t.plate} — {t.model} ({t.truck_type}, {nombre(t.payload_kg)} kg) · <Link href={`/admin/dossier/${t.owner_id}`} className="underline">Fiche</Link></p>
            <DocumentLinks docs={ofCar(t.id)} />
            <button name="approve" value="yes" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Approuver</button>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Annonces de location à valider ({rentals?.length ?? 0})</h2>
        {(rentals ?? []).map((v) => (
          <div key={v.id} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          {rentalPhotos(v.id).length > 0 ? <RentalPhotos photos={rentalPhotos(v.id)} alt={v.model} removable="admin" /> : <p className="text-sm font-semibold">Aucune photo du véhicule.</p>}
          <form action={decideRentalVehicle} className="space-y-2">
            <input type="hidden" name="vehicle" value={v.id} />
            <p className="font-semibold">{v.plate} — {v.model} ({RENTAL_KIND_LABELS[v.kind]}) — <Link href={`/admin/dossier/${v.owner_id}`} className="underline">{name(v.profiles)}</Link>{v.professional ? ", professionnel" : ""}</p>
            <p className="text-sm">{v.area}, {v.city} · {fcfa(v.price_day_fcfa)} par jour · caution {fcfa(v.deposit_fcfa)}</p>
            <DocumentLinks docs={ofCar(v.id)} />
            <input name="reason" aria-label="Motif du refus" placeholder="Motif (obligatoire en cas de refus)" className="w-full rounded border px-2 py-1 text-sm" />
            <div className="flex gap-2">
              <button name="decision" value="accept" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Publier</button>
              <button name="decision" value="reject" className="rounded bg-red-600 px-3 py-1 text-sm font-bold text-white">Refuser</button>
            </div>
          </form>
          </div>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Lignes de transport public à valider ({tpLines?.length ?? 0})</h2>
        {(tpLines ?? []).map((l) => (
          <form key={l.id} action={decideTransportLine} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
            <input type="hidden" name="line" value={l.id} />
            <p className="font-semibold">{TP_MODE_LABELS[l.mode]} {l.code} — {((Array.isArray(l.tp_operators) ? l.tp_operators[0] : l.tp_operators) as { name?: string } | null)?.name}</p>
            <p className="text-sm">{String(l.first_time).slice(0, 5)} à {String(l.last_time).slice(0, 5)}, toutes les {l.frequency_min} min · {fcfa(l.fare_fcfa)}</p>
            <p className="text-sm text-navy/70">{((l.tp_stops ?? []) as { seq: number; name: string; zone: string; offset_min: number }[]).slice().sort((a, b) => a.seq - b.seq).map((s) => `${s.name}, ${s.zone} (${s.offset_min} min)`).join(" → ")}</p>
            <input name="reason" aria-label="Motif du refus" placeholder="Motif (obligatoire en cas de refus)" className="w-full rounded border px-2 py-1 text-sm" />
            <div className="flex flex-wrap gap-2">
              <button name="decision" value="community" className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white">Publier comme communautaire</button>
              <button name="decision" value="official" className="rounded border border-green-600 px-3 py-1 text-sm font-bold text-green-700">Publier comme officielle</button>
              <button name="decision" value="reject" className="rounded bg-red-600 px-3 py-1 text-sm font-bold text-white">Refuser</button>
            </div>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-bold">Litiges de location ({disputes?.length ?? 0})</h2>
        {(disputes ?? []).map((b) => {
          const v = (Array.isArray(b.rental_vehicles) ? b.rental_vehicles[0] : b.rental_vehicles) as { model: string; plate: string } | null;
          return (
            <form key={b.id} action={decideRentalDispute} className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
              <input type="hidden" name="booking" value={b.id} />
              <p className="font-semibold">{b.ref} — {v?.model} ({v?.plate}), du {fmtDay(b.start_date)} au {fmtDay(b.end_date)}</p>
              <p className="text-sm">{b.dispute_by ? (b.dispute_by === b.owner_id ? "Le loueur signale : " : "Le locataire signale : ") : ""}{b.dispute_note}</p>
              {b.start_km !== null && <p className="text-sm">État au départ : {nombre(b.start_km)} km{b.start_note ? ` · ${b.start_note}` : ""}</p>}
              <RentalPhotos title="Photos au départ" photos={rentalPhotos(b.id, "depart")} alt="État au départ" />
              <RentalPhotos title="Photos au retour" photos={rentalPhotos(b.id, "retour")} alt="État au retour" />
              <div className="flex flex-wrap gap-3 text-sm">
                <label>Location rendue au locataire (max {fcfa(b.rental_fcfa)})<input name="refund" type="number" required min={0} max={b.rental_fcfa} className="mt-1 block w-40 rounded border px-2 py-1" /></label>
                <label>Caution versée au loueur (max {fcfa(b.deposit_fcfa)})<input name="kept" type="number" required min={0} max={b.deposit_fcfa} className="mt-1 block w-40 rounded border px-2 py-1" /></label>
              </div>
              <input name="note" aria-label="Motif de la décision" required placeholder="Motif de la décision (visible par les deux parties)" className="w-full rounded border px-2 py-1 text-sm" />
              <button className="rounded bg-green-700 px-3 py-1 text-sm font-bold text-white" type="submit">Trancher et répartir les fonds</button>
            </form>
          );
        })}
      </section>
    </div>
  );
}
