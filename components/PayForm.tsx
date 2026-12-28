import { randomUUID } from "crypto";
import { OPERATORS } from "@/lib/paiements";
import { getTr } from "@/lib/langue";

// Opérateur, montant, numéro : les mêmes champs pour recharger et pour retirer. « key » empêche un double paiement au double clic.
export default function PayForm({ action, min, amount, phone, submit, children }: { action: (f: FormData) => Promise<void>; min: number; amount?: number; phone: string | null; submit: string; children?: React.ReactNode }) {
  const { tr } = getTr();
  const local = (phone ?? "").replace(/^(\+225|00225)/, "").replace(/\D/g, "");
  return (
    <form action={action} className="space-y-3">
      <input type="hidden" name="key" value={randomUUID()} />
      <fieldset><legend className="text-sm font-semibold">{tr("Opérateur", "Operator")}</legend>
        <div className="mt-1 flex flex-wrap gap-2">{Object.entries(OPERATORS).map(([k, l], i) => <label key={k} className="flex cursor-pointer items-center gap-2 rounded border px-3 py-2 font-semibold has-[:checked]:border-navy has-[:checked]:bg-amber/20"><input type="radio" name="operator" value={k} required defaultChecked={i === 0} />{l}</label>)}</div>
      </fieldset>
      <div className="grid gap-3 sm:grid-cols-2">
        <label className="block text-sm font-semibold">{tr("Montant (FCFA)", "Amount (FCFA)")}<input name="amount" type="number" inputMode="numeric" required min={min} max={500000} defaultValue={amount} className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
        <label className="block text-sm font-semibold">{tr("Numéro Mobile Money", "Mobile Money number")}<input name="phone" type="tel" inputMode="tel" required pattern="(\+225|00225)?[\s.\-]?0[157]([\s.\-]?[0-9]){8}" defaultValue={/^0[157]\d{8}$/.test(local) ? local : ""} placeholder="07 00 00 00 00" className="mt-1 block w-full rounded border px-3 py-2 font-normal" /></label>
      </div>
      {children}
      <button className="rounded bg-amber px-5 py-3 font-bold text-navy" type="submit">{submit}</button>
    </form>
  );
}
