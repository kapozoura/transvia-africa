import { getTr } from "@/lib/langue";
import PinField from "@/components/PinField";
import { createClient } from "@/lib/supabase/server";

type Choice = { id: string; name: string; left_fcfa: number | null; threshold_fcfa: number | null };

// Code promo pour tous, et « Payé par » quand une entreprise peut payer ce service pour la personne connectée.
export default async function PayBy({ service, reason = true }: { service: string; reason?: boolean }) {
  const { tr, fcfa } = getTr();
  const list = ((await createClient().rpc("corp_choices", { p_service: service })).data ?? []) as Choice[];
  const limits = list.filter((c) => c.threshold_fcfa !== null);
  return (
    <div className="w-full space-y-2 rounded bg-sand p-3 text-sm font-normal">
      <label className="flex flex-wrap items-center gap-2 font-semibold">{tr("Code promo", "Promo code")} <input name="promo" maxLength={30} autoComplete="off" placeholder={tr("Facultatif", "Optional")} className="w-40 rounded border px-2 py-2 font-normal uppercase placeholder:normal-case" /></label>
      {list.length > 0 && (
        <div className="flex flex-wrap items-center gap-2">
          <label className="block w-full min-w-0 font-semibold">{tr("Payé par", "Paid by")} <select name="company" className="mt-1 block w-full rounded border px-2 py-2 font-normal"><option value="">{tr("Mon Wallet", "My Wallet")}</option>{list.map((c) => <option key={c.id} value={c.id}>{c.name}{c.left_fcfa === null ? "" : ` ${tr("(reste", "(")} ${fcfa(c.left_fcfa)} ${tr("ce mois)", "left this month)")}`}</option>)}</select></label>
          {reason && <input name="corp_reason" maxLength={200} aria-label={tr("Motif pour l'entreprise", "Reason for the company")} placeholder={tr("Motif pour l'entreprise (facultatif)", "Reason for the company (optional)")} className="min-w-0 flex-1 basis-52 rounded border px-2 py-2" />}
        </div>
      )}
      <PinField />
      {limits.map((c) => <p key={c.id} className="text-xs text-navy/70">{c.name} {tr(": au-dessus de", ": above")} {fcfa(c.threshold_fcfa)}{tr(", il faut un accord", ", approval is needed")}{reason ? tr(". Votre demande sera envoyée, sans rien réserver.", ". Your request will be sent, nothing is booked yet.") : tr(", à demander avant depuis la page Entreprise.", ", to request first from the Company page.")}</p>)}
    </div>
  );
}
