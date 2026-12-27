import type { Metadata } from "next";
import Link from "next/link";
import { deviceInfo } from "@/lib/device";
import { getTr } from "@/lib/langue";
import type { PinState } from "@/lib/pin";
import { createClient } from "@/lib/supabase/server";
import { closeDevice, removePin, setPin } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "Sécurité du compte — Transvia Africa" };
type Device = { id: string; agent: string; place: string | null; since: string; last_at: string; open: boolean; here: boolean };

export default async function AccountSecurityPage({ searchParams }: { searchParams: { ok?: string; error?: string } }) {
  const { fr, tr, tx, fmtDate } = getTr();
  const supabase = createClient();
  await supabase.rpc("sec_login_note", deviceInfo());
  const [{ data: pinRows }, { data: rows }] = await Promise.all([supabase.rpc("sec_pin_state"), supabase.rpc("sec_devices")]);
  const pin = ((pinRows ?? []) as PinState[])[0];
  const devices = (rows ?? []) as Device[];
  const open = devices.filter((d) => d.open), past = devices.filter((d) => !d.open);
  const name = (a: string) => (!fr ? a.replace("Appareil inconnu", tr("", "Unknown device")).replace("Navigateur", tr("", "Browser")).replace(" sur ", ` ${tr("", "on (device)").replace(" (device)", "")} `).replace("appareil inconnu", tr("", "unknown device")) : a);
  const field = "mt-1 block w-32 rounded border px-3 py-2 font-normal tracking-widest";
  const box = (n: string, label: string) => <label className="text-sm font-semibold">{label}<input name={n} type="password" inputMode="numeric" pattern="[0-9]{4,6}" minLength={4} maxLength={6} required autoComplete="off" className={field} /></label>;
  const old = pin?.active && !pin.fresh ? box("old", tr("Code actuel", "Current PIN")) : null;
  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2"><h1 className="text-2xl font-extrabold">{tr("Sécurité du compte", "Account security")}</h1><Link href="/compte" className="text-sm font-semibold underline">{tr("Mon compte", "My account")}</Link></div>
      {searchParams.ok && <p role="status" className="rounded bg-green-50 p-3 text-sm font-semibold text-green-700">{tx(searchParams.ok)}</p>}
      {searchParams.error && <p role="alert" className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tx(searchParams.error)}</p>}
      <section className="space-y-3 rounded-xl bg-white p-4 shadow-sm">
        <h2 className="font-bold">{tr("Code PIN avant de payer", "PIN before paying")} : {pin?.active ? tr("activé", "turned on") : tr("désactivé", "turned off")}</h2>
        <p className="text-sm text-navy/70">{tr("Si quelqu'un prend votre téléphone, il ne peut rien payer avec votre Wallet sans ce code. Choisissez 4 à 6 chiffres, différents du code de votre téléphone. Cinq codes faux bloquent les paiements 15 minutes.", "If someone takes your phone, they cannot pay with your Wallet without this PIN. Choose 4 to 6 digits, different from your phone's code. Five wrong tries block payments for 15 minutes.")}</p>
        {pin?.locked_until && <p className="rounded bg-red-50 p-3 text-sm font-semibold text-red-700">{tr("Code bloqué jusqu'au", "Locked until")} {fmtDate(pin.locked_until)}.</p>}
        <form action={setPin} className="flex flex-wrap items-end gap-3">{old}{box("new", pin?.active ? tr("Nouveau code", "New PIN") : tr("Code", "PIN"))}{box("again", tr("Encore une fois", "Again"))}<button className="rounded bg-amber px-4 py-2 font-bold text-navy" type="submit">{pin?.active ? tr("Changer le code", "Change PIN") : tr("Activer le code", "Turn on PIN")}</button></form>
        {pin?.active && <form action={removePin} className="flex flex-wrap items-end gap-3 border-t pt-3">{old}<button className="rounded border border-red-600 px-3 py-2 text-sm font-bold text-red-700" type="submit">{tr("Retirer le code", "Turn off PIN")}</button></form>}
        {pin?.active && !pin.fresh && <p className="text-sm">{tr("Code oublié ? Déconnectez-vous, reconnectez-vous avec votre mot de passe, puis revenez ici dans les 10 minutes : l'ancien code ne sera pas demandé.", "Forgot it? Sign out, sign in again with your password, then come back here within 10 minutes: the old PIN will not be asked.")}</p>}
      </section>
      <section className="space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm">
        <h2 className="text-base font-bold">{tr("Appareils connectés", "Signed-in devices")} ({open.length})</h2>
        {open.map((d) => (
          <div key={d.id} className="flex flex-wrap items-center justify-between gap-2 border-t pt-2">
            <p><b>{name(d.agent)}</b>{d.here ? <span className="ms-1 rounded bg-green-50 px-2 py-0.5 font-semibold text-green-700">{tr("cet appareil", "this device")}</span> : ""}<br />{d.place ? `${d.place} · ` : ""}{tr("connecté le", "signed in on")} {fmtDate(d.since)}</p>
            {!d.here && <form action={closeDevice}><input type="hidden" name="id" value={d.id} /><button className="rounded border border-red-600 px-3 py-2 font-bold text-red-700" type="submit">{tr("Déconnecter", "Sign out")}</button></form>}
          </div>
        ))}
        {open.length > 1 && <form action={closeDevice}><button className="font-semibold underline" type="submit">{tr("Déconnecter tous les autres appareils", "Sign out all other devices")}</button></form>}
        <p className="text-xs text-navy/60">{tr("La ville est approchée. Vous ne reconnaissez pas un appareil ? Déconnectez-le, puis changez votre mot de passe.", "The city is approximate. Don't recognise a device? Sign it out, then change your password.")} <Link href="/auth/nouveau-mot-de-passe" className="underline">{tr("Changer mon mot de passe", "Change my password")}</Link></p>
      </section>
      {past.length > 0 && (
        <details className="rounded-xl bg-white p-4 text-sm shadow-sm"><summary className="cursor-pointer font-bold">{tr("Connexions passées, 90 jours", "Past sign-ins, 90 days")} ({past.length})</summary>
          <ul className="divide-y">{past.map((d) => <li key={d.id} className="py-2">{fmtDate(d.since)} · {name(d.agent)}{d.place ? ` · ${d.place}` : ""}</li>)}</ul></details>
      )}
    </div>
  );
}
