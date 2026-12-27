import { fcfa } from "@/lib/roles";
import { createClient } from "@/lib/supabase/server";

type Choice = { id: string; name: string; left_fcfa: number | null; threshold_fcfa: number | null };

// Code promo pour tous, et « Payé par » quand une entreprise peut payer ce service pour la personne connectée.
export default async function PayBy({ service, reason = true }: { service: string; reason?: boolean }) {
  const list = ((await createClient().rpc("corp_choices", { p_service: service })).data ?? []) as Choice[];
  const limits = list.filter((c) => c.threshold_fcfa !== null);
  return (
    <div className="w-full space-y-2 rounded bg-sand p-3 text-sm font-normal">
      <label className="flex flex-wrap items-center gap-2 font-semibold">Code promo <input name="promo" maxLength={30} autoComplete="off" placeholder="Facultatif" className="w-40 rounded border px-2 py-2 font-normal uppercase placeholder:normal-case" /></label>
      {list.length > 0 && (
        <div className="flex flex-wrap items-center gap-2">
          <label className="font-semibold">Payé par <select name="company" className="ml-1 max-w-full rounded border px-2 py-2 font-normal"><option value="">Mon Wallet</option>{list.map((c) => <option key={c.id} value={c.id}>{c.name}{c.left_fcfa === null ? "" : ` (reste ${fcfa(c.left_fcfa)} ce mois)`}</option>)}</select></label>
          {reason && <input name="corp_reason" maxLength={200} aria-label="Motif pour l'entreprise" placeholder="Motif pour l'entreprise (facultatif)" className="min-w-0 flex-1 rounded border px-2 py-2" />}
        </div>
      )}
      {limits.map((c) => <p key={c.id} className="text-xs text-navy/70">{c.name} : au-dessus de {fcfa(c.threshold_fcfa)}, il faut un accord{reason ? ". Votre demande sera envoyée, sans rien réserver." : ", à demander avant depuis la page Entreprise."}</p>)}
    </div>
  );
}
