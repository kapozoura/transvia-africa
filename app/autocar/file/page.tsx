import type { Metadata } from "next";
import Link from "next/link";
import AutoRefresh from "@/components/AutoRefresh";
import QrCode from "@/components/QrCode";
import StationNav, { NotStation } from "@/components/StationNav";
import { siteOrigin } from "@/lib/bus";
import { QUEUE_TOPICS, type Board } from "@/lib/file";
import { getTr } from "@/lib/langue";
import { cityNames, getPlaces } from "@/lib/pays";
import { createClient } from "@/lib/supabase/server";
import { closeNumber, giveNumber, nextNumber, openQueue } from "./actions";

export const dynamic = "force-dynamic";
export const metadata: Metadata = { title: "File d'attente en gare — Transvia Africa" };
type Queue = { id: string; city: string; open: boolean; waiting: number; served: number; minutes: number | null };

export default async function QueuePage({ searchParams }: { searchParams: { f?: string; g?: string; m?: string; ok?: string; error?: string } }) {
  const { tr, tx } = getTr();
  const supabase = createClient();
  const places = await getPlaces();
  const [{ data: spaces }, { data }] = await Promise.all([supabase.rpc("bus_my_space"), supabase.rpc("queue_mine")]);
  if (!spaces || spaces.length === 0) return <NotStation />;
  const queues = (data ?? []) as Queue[];
  const q = queues.find((x) => x.id === searchParams.f) ?? queues.find((x) => x.open);
  const desk = (searchParams.g ?? "").trim().slice(0, 8).toUpperCase(), topic = QUEUE_TOPICS[searchParams.m ?? ""] ? searchParams.m! : "";
  const board = q ? (((await supabase.rpc("queue_board", { p_queue: q.id })).data ?? []) as Board[])[0] : undefined;
  const here = board?.called.find((c) => c.desk === desk);
  const card = "space-y-3 rounded-xl bg-white p-4 text-sm shadow-sm", field = "rounded border px-2 py-2", navy = "rounded bg-navy px-3 py-2 font-bold text-white";
  const Keep = () => <><input type="hidden" name="queue" value={q!.id} /><input type="hidden" name="desk" value={desk} /><input type="hidden" name="topic" value={topic} /></>;
  return (
    <div className="space-y-5">
      <StationNav title={tr("File d'attente en gare", "Station queue")} current="/autocar/file" ok={searchParams.ok} error={searchParams.error} />
      {q && desk && <AutoRefresh seconds={10} />}
      {q && (
        <section className={card}>
          <h2 className="text-base font-bold">{tr("Gare :", "Station:")} {q.city} · {q.waiting} {tr("en attente", "waiting")}</h2>
          <p>{q.served} {tr("servi(s) aujourd'hui", "served today")}{q.minutes !== null ? ` · ${tr("attente moyenne :", "average wait:")} ${q.minutes} min` : ""}</p>
          <form className="flex flex-wrap items-end gap-2">
            <input type="hidden" name="f" value={q.id} />
            <label>{tr("Mon guichet", "My desk")}<input name="g" required maxLength={8} defaultValue={desk} placeholder="1" className={`${field} mt-1 block w-24`} /></label>
            <label>{tr("J'appelle", "I call")}<select name="m" defaultValue={topic} className={`${field} mt-1 block`}><option value="">{tr("Tout le monde", "Everyone")}</option>{Object.entries(QUEUE_TOPICS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select></label>
            <button className="rounded border px-3 py-2 font-bold" type="submit">{tr("Choisir", "Choose")}</button>
          </form>
          {desk && (
            <div className="space-y-3 rounded bg-sand p-4 text-center">
              <p>{tr("Au guichet", "At desk")} {desk}</p>
              <p className="text-5xl font-extrabold tabular-nums">{here?.number ?? "—"}</p>
              <div className="flex flex-wrap justify-center gap-2">
                <form action={nextNumber}><Keep /><button className="rounded bg-amber px-5 py-3 text-base font-bold text-navy" type="submit">{tr("Appeler le suivant", "Call the next one")}</button></form>
                {here && <form action={closeNumber} className="flex gap-2"><Keep /><button name="served" value="oui" className="rounded bg-green-600 px-4 py-3 font-bold text-white">{tr("Servi", "Served")}</button><button name="served" value="non" className="rounded border bg-white px-4 py-3 font-bold">{tr("Absent", "Not there")}</button></form>}
              </div>
            </div>
          )}
          {q.open && <form action={giveNumber} className="flex flex-wrap items-center gap-2 border-t pt-3"><Keep /><label>{tr("Donner un numéro à une personne sans téléphone :", "Give a number to someone without a phone:")} <select name="motif" className={field}>{Object.entries(QUEUE_TOPICS).map(([k, l]) => <option key={k} value={k}>{tx(l)}</option>)}</select></label><button className={navy} type="submit">{tr("Donner", "Give")}</button></form>}
          <div className="flex flex-wrap items-center gap-4 border-t pt-3">
            <QrCode text={`${siteOrigin()}/file/${q.id}`} label={tr("QR code de la file d'attente", "Queue QR code")} />
            <div className="min-w-[12rem] flex-1 space-y-2"><p>{tr("Affichez ce QR code à l'entrée : chacun prend son numéro avec son téléphone et sera prévenu.", "Put this QR code up at the entrance: people take their number with their phone and get notified.")}</p><Link href={`/file/${q.id}?ecran=1`} className="inline-block rounded border px-3 py-2 font-bold">{tr("Écran d'appel pour la salle", "Call screen for the waiting room")}</Link></div>
          </div>
        </section>
      )}
      <section className={card}>
        <h2 className="text-base font-bold">{tr("Mes gares", "My stations")}</h2>
        {cityNames(places).map((city) => { const x = queues.find((y) => y.city === city); return (
          <form key={city} action={openQueue} className="flex flex-wrap items-center justify-between gap-2 border-t pt-2"><input type="hidden" name="city" value={city} />
            <span><b>{city}</b> · {x?.open ? tr("file ouverte", "queue open") : tr("file fermée", "queue closed")}</span>
            <span className="flex gap-2">{x?.open && x.id !== q?.id && <Link href={`/autocar/file?f=${x.id}`} className="rounded border px-3 py-1 font-bold">{tr("Voir", "View")}</Link>}<button name="open" value={x?.open ? "non" : "oui"} className="rounded border px-3 py-1 font-bold">{x?.open ? tr("Fermer", "Close") : tr("Ouvrir", "Open")}</button></span>
          </form>); })}
        <p className="text-xs text-navy/60">{tr("Les numéros repartent à 1 chaque jour.", "Numbers start again at 1 every day.")}</p>
      </section>
    </div>
  );
}
