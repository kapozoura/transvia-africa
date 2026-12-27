"use client";

import { createContext, useContext } from "react";
import { toEn } from "@/lib/en";
import { LOCALES, type Lang, type Words } from "@/lib/langs";

// Langue des composants interactifs. Le serveur n'envoie que les mots dont ils ont besoin.
const Ctx = createContext<{ lang: Lang; words: Words }>({ lang: "fr", words: {} });
export default function LangProvider({ lang, words, children }: { lang: Lang; words: Words; children: React.ReactNode }) {
  return <Ctx.Provider value={{ lang, words }}>{children}</Ctx.Provider>;
}
export function useTr() {
  const { lang, words } = useContext(Ctx);
  const w = (en: string) => words[en] ?? en;
  return { lang, locale: LOCALES[lang], tr: (fr: string, en: string) => (lang === "fr" ? fr : w(en)), tx: (text: string) => (lang === "fr" ? text : toEn(text, w)) };
}
