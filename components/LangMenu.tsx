"use client";

import { useRef } from "react";
import { setLang } from "@/app/langue";
import { LANGS, type Lang } from "@/lib/langs";

export default function LangMenu({ lang, label }: { lang: Lang; label: string }) {
  const form = useRef<HTMLFormElement>(null);
  return (
    <form ref={form} action={setLang}>
      <select key={lang} name="lang" defaultValue={lang} aria-label={label} onChange={() => form.current?.requestSubmit()} className="max-w-28 max-[374px]:max-w-24 max-[339px]:max-w-16 rounded border border-white/40 bg-navy px-1 py-1 text-sm font-bold text-white">
        {LANGS.map(([k, name]) => <option key={k} value={k} lang={k}>{name}</option>)}
      </select>
      <noscript><button className="ms-1 underline">OK</button></noscript>
    </form>
  );
}
