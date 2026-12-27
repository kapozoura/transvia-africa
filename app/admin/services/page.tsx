import AdminNav from "@/components/AdminNav";
import { ServiceBadge } from "@/components/Icon";
import { fmtDate } from "@/lib/roles";
import { SERVICES } from "@/lib/services";
import { createClient } from "@/lib/supabase/server";
import { closeService, openService } from "../actions";

export const dynamic = "force-dynamic";

type Closed = { service: string; reason: string; until: string | null };

export default async function ServicesPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { data, error } = await createClient().rpc("svc_closed");
  const closed = new Map(((data ?? []) as Closed[]).map((c) => [c.service, c]));
  return (
    <div className="space-y-5">
      <AdminNav current="/admin/services" ok={searchParams.ok} error={searchParams.error} />
      <h1 className="text-2xl font-extrabold">Suspendre un service</h1>
      <p className="text-sm">Un service suspendu n&apos;accepte plus aucune nouvelle réservation. Ce qui est déjà réservé ou payé continue jusqu&apos;au bout. Le motif est affiché aux clients, et les professionnels du service sont prévenus.</p>
      {error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">L&apos;état des services n&apos;a pas pu être chargé : rechargez la page.</p>}
      {!error && SERVICES.map((s) => {
        const c = closed.get(s.key);
        return (
          <section key={s.key} className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
            <div className="flex items-center gap-3"><ServiceBadge name={s.key} color={s.color} size={36} /><h2 className="text-base font-bold">{s.fr}</h2><span className={`ms-auto font-bold ${c ? "text-red-700" : "text-green-700"}`}>{c ? "Suspendu" : "Ouvert"}</span></div>
            {c ? (
              <form action={openService} className="flex flex-wrap items-center justify-between gap-2"><input type="hidden" name="service" value={s.key} />
                <p>{c.reason}{c.until ? ` · réouverture prévue : ${fmtDate(c.until)}` : " · jusqu'à votre décision"}</p><button className="rounded bg-green-700 px-4 py-2 font-bold text-white" type="submit">Rouvrir {s.fr}</button></form>
            ) : (
              <details><summary className="cursor-pointer font-semibold underline">Suspendre</summary>
                <form action={closeService} className="mt-2 grid gap-2 sm:grid-cols-2"><input type="hidden" name="service" value={s.key} />
                  <label className="sm:col-span-2">Motif affiché aux clients<input name="reason" required minLength={5} maxLength={200} placeholder="Exemple : routes coupées par les pluies" className="mt-1 block w-full rounded border px-3 py-2" /></label>
                  <label>Réouverture automatique (facultatif, heure d&apos;Abidjan)<input name="until" type="datetime-local" className="mt-1 block w-full rounded border px-3 py-2" /></label>
                  <button className="self-end rounded bg-red-600 px-4 py-2 font-bold text-white" type="submit">Suspendre {s.fr}</button>
                </form>
              </details>
            )}
          </section>
        );
      })}
    </div>
  );
}
