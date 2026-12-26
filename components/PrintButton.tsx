"use client";

export default function PrintButton({ label }: { label: string }) {
  return <button type="button" onClick={() => window.print()} className="rounded bg-navy px-4 py-2 font-bold text-white print:hidden">{label}</button>;
}
