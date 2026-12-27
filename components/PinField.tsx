import Link from "next/link";
import { getTr } from "@/lib/langue";
import type { PinState } from "@/lib/pin";
import { createClient } from "@/lib/supabase/server";

// Champ affiché seulement aux personnes qui ont choisi un code PIN.
export default async function PinField() {
  const s = (((await createClient().rpc("sec_pin_state")).data ?? []) as PinState[])[0];
  if (!s?.active) return null;
  const { tr } = getTr();
  if (s.locked_until) return <p role="alert" className="text-sm font-semibold text-red-700">{tr("Code PIN bloqué après cinq essais faux : attendez 15 minutes.", "PIN locked after five wrong tries: wait 15 minutes.")}</p>;
  return (
    <label className="flex flex-wrap items-center gap-2 text-sm font-semibold">{tr("Code PIN", "PIN")}
      <input name="pin" type="password" inputMode="numeric" pattern="[0-9]{4,6}" minLength={4} maxLength={6} required autoComplete="off" className="w-28 rounded border px-2 py-2 font-normal tracking-widest" />
      <Link href="/compte/securite" className="font-normal underline">{tr("Code oublié ?", "Forgot it?")}</Link>
    </label>
  );
}
