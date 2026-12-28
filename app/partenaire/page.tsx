import type { Metadata } from "next";
import Link from "next/link";
import { ServiceBadge } from "@/components/Icon";
import { getTr } from "@/lib/langue";
import { GROUPS, isDone, jobOf, nextStep, stepLabel, type StepRow } from "@/lib/partenaires";
import { ROLE_LABELS } from "@/lib/roles";
import { SERVICES } from "@/lib/services";
import { createClient } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Devenir partenaire — Transvia Africa", description: "Compagnies d'autocar, chauffeurs, coursiers, transporteurs, loueurs : travaillez avec Transvia, étape par étape." };

export default async function PartnerPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { tr, tx } = getTr();
  const supabase = createClient();
  const { data: { user } } = await supabase.auth.getUser();
  const mine = user ? ((await supabase.rpc("partner_mine")).data ?? []) as { role: string; started: boolean; steps: StepRow[] }[] : [];
  const color = (key: string) => SERVICES.find((s) => s.key === key)!.color;
  return (
    <div className="space-y-5">
      <h1 className="text-2xl font-extrabold">{tr("Devenir partenaire", "Become a partner")}</h1>
      <p>{tr("Choisissez votre métier. Transvia vous montre les étapes dans l'ordre, ce qui est fait et ce qui manque. L'inscription est gratuite : une commission est prise seulement quand vous gagnez.", "Choose your line of work. Transvia shows you the steps in order, what is done and what is missing. Signing up is free: a commission is taken only when you earn.")}</p>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {mine.length > 0 && (
        <section className="space-y-2 rounded-xl bg-white p-4 shadow-sm">
          <h2 className="font-bold">{tr("Mes démarches", "My applications")}</h2>
          {mine.map((m) => {
            const job = jobOf(m.role), next = nextStep(m.steps), ready = m.steps.filter((s) => s.state === "fait").length;
            return job && (
              <Link key={m.role} href={`/partenaire/${m.role}`} className="flex flex-wrap items-center justify-between gap-2 border-t pt-2 text-sm">
                <span className="min-w-0"><b>{tx(ROLE_LABELS[m.role])}</b><span className="block text-navy/70">{isDone(m.steps) ? tr("Tout est prêt", "All set") : next ? <>{next.state === "attente" ? tr("Chez Transvia :", "With Transvia:") : tr("À vous :", "Your turn:")} {tr(...stepLabel(job, next.step))}</> : null}</span></span>
                <span className="font-bold">{ready}/{m.steps.length}{isDone(m.steps) ? " ✓" : ""}</span>
              </Link>
            );
          })}
        </section>
      )}
      {GROUPS.map((g) => (
        <section key={g.title[0]} className="space-y-3">
          <h2 className="font-bold">{tr(...g.title)}</h2>
          <div className="grid gap-3 sm:grid-cols-2">
            {g.jobs.map((j) => (
              <Link key={j.role} href={`/partenaire/${j.role}`} className="flex items-start gap-3 rounded-xl bg-white p-4 text-sm shadow-sm hover:ring-2 hover:ring-amber">
                <ServiceBadge name={j.service} color={color(j.service)} />
                <span className="min-w-0"><span className="block text-base font-bold">{tx(ROLE_LABELS[j.role])}</span><span className="block">{tr(...j.text)}</span><span className="mt-1 block font-semibold text-green-700">{tr(...j.earn)}</span></span>
              </Link>
            ))}
          </div>
        </section>
      ))}
      <p className="text-sm">{tr("Une question avant de commencer ?", "A question before you start?")} <Link href="/aide" className="font-semibold underline">{tr("Écrire à l'équipe", "Write to the team")}</Link></p>
    </div>
  );
}
