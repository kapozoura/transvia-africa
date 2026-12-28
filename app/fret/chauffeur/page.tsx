import NotificationPermission from "@/components/NotificationPermission";
import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import type { Photo } from "@/components/ColisPhotos";
import DriverLive from "@/components/DriverLive";
import FretMaintenance from "@/components/FretMaintenance";
import FretNav from "@/components/FretNav";
import { JobCard, OpenList, TruckList } from "@/components/FretParts";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { type Job, type OpenMission, type Truck } from "@/lib/fret";
import { dayPlus } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { answerFleet, endDriver } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Chauffeur Fret — Transvia Africa" };
const HERE = "/fret/chauffeur";

export default async function FretDriverPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, starsText } = getTr();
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
  // Un camion peut porter plusieurs marchandises pour la même route : une seule position, vue par tous ces clients.
  const moving = active.find((j) => j.status === "en_cours");
  return (
    <div className="space-y-5">
      {driver && <><AutoRefresh seconds={30} /><NotificationPermission compact /></>}
      <h1 className="text-2xl font-extrabold">{tr("Chauffeur Fret", "Freight driver")}</h1>
      <FretNav current={HERE} ok={searchParams.ok} error={searchParams.error} />
      {!driver && (
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Vous avez votre propre camion : demandez le rôle « Chauffeur Fret (indépendant) ». Vous conduisez pour une entreprise : demandez « Chauffeur Fret salarié », seul le permis C est à fournir. Les demandes se font depuis", "If you have your own truck, request the “Freight driver (independent)” role. If you drive for a company, request “Employed freight driver”: only the C licence is needed. Requests are made from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link>.</p>
      )}
      {fleets.map((f) => (
        <div key={f.fleet_id} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p>{f.status === "proposee" ? <><b>{f.name}</b> {tr("vous propose de conduire ses camions.", "invites you to drive its trucks.")}</> : <>{tr("Vous conduisez pour", "You drive for")} <b>{f.name}</b>.</>}</p>
          {f.status === "proposee" ? (
            <form action={answerFleet} className="flex gap-2"><input type="hidden" name="fleet" value={f.fleet_id} /><button name="answer" value="oui" className="rounded bg-green-700 px-3 py-2 font-bold text-white">{tr("Accepter", "Accept")}</button><button name="answer" value="non" className="rounded border px-3 py-2 font-bold">{tr("Refuser", "Decline")}</button></form>
          ) : <form action={endDriver}><input type="hidden" name="from" value={HERE} /><input type="hidden" name="fleet" value={f.fleet_id} /><input type="hidden" name="driver" value={user!.id} /><button className="font-semibold underline" type="submit">{tr("Quitter cette flotte", "Leave this fleet")}</button></form>}
        </div>
      ))}
      {driver && !own && fleets.length === 0 && <p className="text-sm">{tr("Donnez votre adresse e-mail Transvia à votre employeur : il vous ajoutera à sa flotte.", "Give your Transvia e-mail address to your employer: they will add you to their fleet.")}</p>}
      {driver && <section className="space-y-3"><h2 className="font-bold">{tr("Mes missions (", "My jobs (")}{active.length})</h2>{active.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune mission en ce moment.", "No job at the moment.")}</p>}{moving && <div className="rounded-xl bg-white p-2 shadow-sm"><DriverLive key={moving.truck_id} kind="fret" ride={moving.id} hold={moving.truck_id} /></div>}{active.map((m) => <JobCard key={m.id} m={m} from={HERE} photos={photos.get(m.id) ?? []} />)}</section>}
      {own && <OpenList missions={open} from={HERE} />}
      {own && <TruckList trucks={trucks} docs={docs} from={HERE} money />}
      {own && <FretMaintenance trucks={trucks} from={HERE} />}
      {own && (
        <section className="space-y-1 rounded-xl bg-white p-4 text-sm shadow-sm">
          <p>{tr("Votre note :", "Your rating:")} <b>{starsText(stars?.stars ?? null, stars?.ratings ?? 0)}</b> · <a href={`/fret/releve?type=transporteur&mois=${today.slice(0, 7)}`} className="font-semibold underline">{tr("Télécharger mon relevé du mois", "Download my statement for the month")}</a></p>
          {(stars?.comments ?? []).map((c, i) => <p key={i} className="text-navy/70">{c.stars} ★ « {c.comment} »</p>)}
        </section>
      )}
      {past.length > 0 && <details className="space-y-3"><summary className="cursor-pointer font-bold">{tr("Missions terminées, 30 derniers jours (", "Jobs completed, last 30 days (")}{past.length})</summary>{past.map((m) => <JobCard key={m.id} m={m} from={HERE} photos={photos.get(m.id) ?? []} />)}</details>}
    </div>
  );
}
