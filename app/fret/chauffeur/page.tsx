import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import type { Photo } from "@/components/ColisPhotos";
import FretMaintenance from "@/components/FretMaintenance";
import FretNav from "@/components/FretNav";
import { JobCard, OpenList, TruckList } from "@/components/FretParts";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { starsText, type Job, type OpenMission, type Truck } from "@/lib/fret";
import { dayPlus } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { answerFleet, endDriver } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Chauffeur Fret — Transvia Africa" };
const HERE = "/fret/chauffeur";

export default async function FretDriverPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  await supabase.rpc("fret_sweep");
  const { data: roleRows } = await supabase.from("profile_roles").select("role").eq("profile_id", user!.id).eq("status", "actif").in("role", ["chauffeur_fret", "chauffeur_fret_salarie", "flotte_fret"]);
  const roles = (roleRows ?? []).map((r) => r.role as string);
  const own = roles.includes("chauffeur_fret");
  const driver = own || roles.includes("chauffeur_fret_salarie");
  const today = dayPlus(0);
  const [jobs, fleets, trucks, open, stars, docs] = await Promise.all([
    supabase.rpc("fret_jobs").then((r) => ((r.data ?? []) as Job[]).filter((j) => j.i_drive)),
    supabase.rpc("fret_my_fleets").then((r) => (r.data ?? []) as { fleet_id: string; name: string; status: string }[]),
    own ? supabase.rpc("fret_my_trucks", { p_from: `${today.slice(0, 7)}-01`, p_to: today }).then((r) => (r.data ?? []) as Truck[]) : [],
    own ? supabase.rpc("fret_open_missions").then((r) => (r.data ?? []) as OpenMission[]) : [],
    own ? supabase.rpc("fret_my_stars").then((r) => (r.data ?? [])[0] as { stars: number | null; ratings: number; comments: { stars: number; comment: string }[] | null } | undefined) : undefined,
    own ? supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).eq("subject", "vehicule").is("replaced_at", null).then((r) => (r.data ?? []) as Doc[]) : [],
  ]);
  const active = jobs.filter((j) => j.status === "acceptee" || j.status === "en_cours");
  const past = jobs.filter((j) => !active.includes(j));
  const photos = new Map(await Promise.all(jobs.map(async (j) => [j.id, ((await supabase.rpc("fret_photo_list", { p_mission: j.id })).data ?? []) as Photo[]] as const)));
  return (
    <div className="space-y-5">
      {driver && <AutoRefresh seconds={30} />}
      <h1 className="text-2xl font-extrabold">Chauffeur Fret</h1>
      <FretNav current={HERE} ok={searchParams.ok} error={searchParams.error} />
      {!driver && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">Vous avez votre propre camion : demandez le rôle « Chauffeur Fret (indépendant) ». Vous conduisez pour une entreprise : demandez « Chauffeur Fret salarié », seul le permis C est à fournir. Les demandes se font depuis <Link href="/compte" className="underline">Mon compte</Link>.</p>
      )}
      {fleets.map((f) => (
        <div key={f.fleet_id} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p>{f.status === "proposee" ? <><b>{f.name}</b> vous propose de conduire ses camions.</> : <>Vous conduisez pour <b>{f.name}</b>.</>}</p>
          {f.status === "proposee" ? (
            <form action={answerFleet} className="flex gap-2"><input type="hidden" name="fleet" value={f.fleet_id} /><button name="answer" value="oui" className="rounded bg-green-600 px-3 py-2 font-bold text-white">Accepter</button><button name="answer" value="non" className="rounded border px-3 py-2 font-bold">Refuser</button></form>
          ) : <form action={endDriver}><input type="hidden" name="from" value={HERE} /><input type="hidden" name="fleet" value={f.fleet_id} /><input type="hidden" name="driver" value={user!.id} /><button className="font-semibold underline" type="submit">Quitter cette flotte</button></form>}
        </div>
      ))}
      {driver && !own && fleets.length === 0 && <p className="text-sm">Donnez votre adresse e-mail Transvia à votre employeur : il vous ajoutera à sa flotte.</p>}
      {driver && <section className="space-y-3"><h2 className="font-bold">Mes missions ({active.length})</h2>{active.length === 0 && <p className="text-sm text-navy/60">Aucune mission en ce moment.</p>}{active.map((m) => <JobCard key={m.id} m={m} from={HERE} photos={photos.get(m.id) ?? []} />)}</section>}
      {own && <OpenList missions={open} from={HERE} />}
      {own && <TruckList trucks={trucks} docs={docs} from={HERE} money />}
      {own && <FretMaintenance trucks={trucks} from={HERE} />}
      {own && (
        <section className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p>Votre note : <b>{starsText(stars?.stars ?? null, stars?.ratings ?? 0)}</b> · <a href={`/fret/releve?type=transporteur&mois=${today.slice(0, 7)}`} className="font-semibold underline">Télécharger mon relevé du mois</a></p>
          {(stars?.comments ?? []).map((c, i) => <p key={i} className="text-navy/70">{c.stars} ★ « {c.comment} »</p>)}
        </section>
      )}
      {past.length > 0 && <details className="space-y-3"><summary className="cursor-pointer font-bold">Missions terminées, 30 derniers jours ({past.length})</summary>{past.map((m) => <JobCard key={m.id} m={m} from={HERE} photos={photos.get(m.id) ?? []} />)}</details>}
    </div>
  );
}
