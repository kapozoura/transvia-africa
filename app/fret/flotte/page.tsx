import { getTr } from "@/lib/langue";
import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import type { Photo } from "@/components/ColisPhotos";
import FretMaintenance from "@/components/FretMaintenance";
import FretNav from "@/components/FretNav";
import { JobCard, OpenList, TruckList, driverChoices } from "@/components/FretParts";
import { monthRange } from "@/lib/csv";
import { DOC_COLUMNS, type Doc } from "@/lib/documents";
import { num, type Job, type OpenMission, type Person, type Truck } from "@/lib/fret";
import { ROLE_STATUS, dayPlus } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";
import { endDriver, inviteDriver, saveFleet } from "../actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Flotte de camions — Transvia Africa" };
const HERE = "/fret/flotte";

export default async function FretFleetPage({ searchParams }: { searchParams: { mois?: string; ok?: string; error?: string } }) {
  const { tr, tx, starsText, fcfa } = getTr();
  const supabase = createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const month = monthRange(searchParams.mois ?? "") ? searchParams.mois! : dayPlus(0).slice(0, 7);
  const range = monthRange(month)!;
  const period = { p_from: range.from, p_to: range.to };
  const { data: role } = await supabase.from("profile_roles").select("status").eq("profile_id", user!.id).eq("role", "flotte_fret").maybeSingle();
  if (role?.status !== "actif") {
    return (
      <div className="space-y-5">
        <h1 className="text-2xl font-extrabold">{tr("Flotte de camions", "Truck fleet")}</h1>
        <FretNav current={HERE} ok={searchParams.ok} error={searchParams.error} />
        <p className="rounded-xl bg-amber/20 p-4 text-sm font-semibold">{tr("Cet espace est pour une entreprise qui a plusieurs camions et des chauffeurs salariés. Le rôle « Entreprise de transport Fret » n'est pas actif (", "This space is for a company with several trucks and employed drivers. The “Freight transport company” role is not active (")}{role ? tx(ROLE_STATUS[role.status]) : tr("non demandé", "not requested")}{tr("). Demandez-le depuis", "). Request it from")} <Link href="/compte" className="underline">{tr("Mon compte", "My account")}</Link> {tr("; l'équipe Transvia le valide après vérification.", "; the Transvia team approves it after checking.")}</p>
      </div>
    );
  }
  await supabase.rpc("fret_sweep");
  const [name, trucks, people, jobs, open, docs, stars] = await Promise.all([
    supabase.rpc("fret_fleet_name").then((r) => r.data as string | null),
    supabase.rpc("fret_my_trucks", period).then((r) => (r.data ?? []) as Truck[]),
    supabase.rpc("fret_fleet_people", period).then((r) => (r.data ?? []) as Person[]),
    supabase.rpc("fret_jobs").then((r) => ((r.data ?? []) as Job[]).filter((j) => j.i_carry)),
    supabase.rpc("fret_open_missions").then((r) => (r.data ?? []) as OpenMission[]),
    supabase.from("documents").select(DOC_COLUMNS).eq("owner_id", user!.id).eq("subject", "vehicule").is("replaced_at", null).then((r) => (r.data ?? []) as Doc[]),
    supabase.rpc("fret_my_stars").then((r) => (r.data ?? [])[0] as { stars: number | null; ratings: number } | undefined),
  ]);
  const drivers = driverChoices(people, tr("Moi-même", "Myself"));
  const active = jobs.filter((j) => j.status === "acceptee" || j.status === "en_cours");
  const past = jobs.filter((j) => !active.includes(j));
  const photos = new Map(await Promise.all(jobs.map(async (j) => [j.id, ((await supabase.rpc("fret_photo_list", { p_mission: j.id })).data ?? []) as Photo[]] as const)));
  const sum = (k: "missions" | "km" | "gross_fcfa" | "commission_fcfa" | "net_fcfa") => trucks.reduce((t, x) => t + Number(x[k]), 0);
  const figures: [string, string | number][] = [[tr("Livraisons", "Deliveries"), sum("missions")], [tr("Distance livrée", "Distance delivered"), `${num(sum("km"))} km`], [tr("Note des clients", "Customer rating"), starsText(stars?.stars ?? null, stars?.ratings ?? 0)], [tr("Encaissé", "Collected"), fcfa(sum("gross_fcfa"))], [tr("Commission Transvia (8 %)", "Transvia commission (8%)"), fcfa(sum("commission_fcfa"))], [tr("Net pour vous", "Net for you"), fcfa(sum("net_fcfa"))]];
  return (
    <div className="space-y-5">
      <AutoRefresh seconds={45} />
      <h1 className="text-2xl font-extrabold">{name ?? tr("Flotte de camions", "Truck fleet")}</h1>
      <FretNav current={HERE} ok={searchParams.ok} error={searchParams.error} />
      <form action={saveFleet} className="flex flex-wrap items-center gap-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <label className="font-semibold">{tr("Nom de l'entreprise", "Company name")} <input name="name" required minLength={2} maxLength={60} defaultValue={name ?? ""} className="ms-1 rounded border px-2 py-2 font-normal" /></label>
        <button className="rounded bg-navy px-3 py-2 font-bold text-white" type="submit">{tr("Enregistrer", "Save")}</button>
      </form>

      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="text-base font-bold">{tr("Chiffres du mois", "Figures for the month")}</h2>
          <form className="flex flex-wrap items-center gap-2"><input name="mois" type="month" required aria-label={tr("Mois", "Month")} defaultValue={month} pattern="20[0-9]{2}-[0-9]{2}" className="rounded border px-2 py-1" /><button className="rounded border px-3 py-1 font-bold" type="submit">{tr("Voir", "View")}</button><a href={`/fret/releve?type=transporteur&mois=${month}`} className="rounded bg-navy px-3 py-1 font-bold text-white">{tr("Relevé", "Statement")}</a></form>
        </div>
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">{figures.map(([l, v]) => <div key={tx(l)} className="rounded bg-sand p-2"><p className="text-xs">{tx(l)}</p><p className="font-extrabold">{v}</p></div>)}</div>
      </section>

      <section className="space-y-3"><h2 className="font-bold">{tr("Missions en cours et à venir (", "Current and upcoming jobs (")}{active.length})</h2>{active.length === 0 && <p className="text-sm text-navy/70">{tr("Aucune mission.", "No job.")}</p>}{active.map((m) => <JobCard key={m.id} m={m} from={HERE} photos={photos.get(m.id) ?? []} trucks={trucks} drivers={drivers} />)}</section>
      <OpenList missions={open} from={HERE} drivers={drivers} />

      <section className="space-y-2 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">{tr("Mes chauffeurs (", "My drivers (")}{people.length})</h2>
        {people.map((p) => (
          <div key={p.driver_id} className="space-y-1 border-t pt-2">
            <p><b>{p.me ? `${p.full_name} ${tr("(vous)", "(you)")}` : p.full_name}</b>{p.phone && !p.me ? <> · <a href={`tel:${p.phone}`} className="underline">{p.phone}</a></> : ""}{p.status === "proposee" ? tr(" · invitation envoyée", " · invitation sent") : ""}</p>
            {p.problem && <p className="font-semibold text-red-700">{tx(p.problem)}</p>}
            {p.status === "active" && <p>{p.upcoming} {tr("mission(s) en cours ou à venir · ce mois :", "current or upcoming job(s) · this month:")} {p.delivered} {tr("livraison(s),", "delivery(ies),")} {num(p.km)} km{p.dropped > 0 ? `, ${p.dropped} ${tr("enlèvement(s) manqué(s)", "missed pick-up(s)")}` : ""} · {starsText(p.stars, p.ratings)}</p>}
            {!p.me && <form action={endDriver}><input type="hidden" name="from" value={HERE} /><input type="hidden" name="fleet" value={user!.id} /><input type="hidden" name="driver" value={p.driver_id} /><button className="font-semibold underline" type="submit">{p.status === "proposee" ? tr("Annuler l'invitation", "Cancel the invitation") : tr("Retirer de la flotte", "Remove from the fleet")}</button></form>}
          </div>
        ))}
        <form action={inviteDriver} className="flex flex-wrap gap-2 border-t pt-3">
          <input name="email" type="email" required aria-label={tr("E-mail du chauffeur", "Driver's e-mail")} placeholder={tr("E-mail Transvia du chauffeur", "Driver's Transvia e-mail")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />
          <button className="rounded bg-amber px-3 py-2 font-bold text-navy" type="submit">{tr("Inviter", "Invite")}</button>
        </form>
        <p className="text-xs text-navy/70">{tr("Le chauffeur doit avoir le rôle « Chauffeur Fret salarié » : seul son permis C est demandé. Vos missions sont payées sur votre Wallet ; le chauffeur ne voit pas les montants et vous le payez selon son contrat.", "The driver must have the “Employed freight driver” role: only their C licence is needed. Your jobs are paid to your Wallet; the driver does not see the amounts and you pay them according to their contract.")}</p>
      </section>

      <TruckList trucks={trucks} docs={docs} from={HERE} money />
      <FretMaintenance trucks={trucks} from={HERE} />
      {past.length > 0 && <details className="space-y-3"><summary className="cursor-pointer font-bold">{tr("Missions terminées, 30 derniers jours (", "Jobs completed, last 30 days (")}{past.length})</summary>{past.map((m) => <JobCard key={m.id} m={m} from={HERE} photos={photos.get(m.id) ?? []} />)}</details>}
    </div>
  );
}
