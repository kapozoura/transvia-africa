import { getTr } from "@/lib/langue";

export type Signed = { parcel_id: string; name: string; path: string; signed_at: string };
export default function Signature({ s }: { s: Signed }) {
  const { tr, fmtDate } = getTr();
  return (
    <figure className="w-fit rounded border p-2 text-sm">
      <svg viewBox="0 0 300 120" role="img" aria-label={`Signature : ${s.name}`} className="h-20 w-auto"><path d={s.path} fill="none" stroke="#12213B" strokeWidth={2.5} strokeLinecap="round" strokeLinejoin="round" /></svg>
      <figcaption>{tr("Signé par", "Signed by")} <b>{s.name}</b>, {fmtDate(s.signed_at)}</figcaption>
    </figure>
  );
}
