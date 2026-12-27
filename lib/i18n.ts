import { cookies } from "next/headers";
import ar from "@/lib/langues/ar";
import es from "@/lib/langues/es";
import pt from "@/lib/langues/pt";
import ru from "@/lib/langues/ru";
import zh from "@/lib/langues/zh";
import { CLIENT_WORDS } from "@/lib/langues/client";
import { LOCALES, isLang, type Lang, type Words } from "@/lib/langs";

export type { Lang };
export const LANG_COOKIE = "tv_lang";
export const getLang = (): Lang => { const v = cookies().get(LANG_COOKIE)?.value; return isLang(v) ? v : "fr"; };
// Dictionnaires : du texte anglais vers la langue. Chargés par le serveur seulement.
const DICT: Partial<Record<Lang, Words>> = { es, pt, ar, zh, ru };
export const wordOf = (lang: Lang) => { const d = DICT[lang]; return (en: string) => d?.[en] ?? en; };
// Les seuls mots envoyés au téléphone : ceux des composants interactifs.
export const clientWords = (lang: Lang): Words => { const d = DICT[lang]; return d ? Object.fromEntries(CLIENT_WORDS.filter((k) => d[k]).map((k) => [k, d[k]])) : {}; };
// Les textes français et anglais sont écrits côte à côte : t("Connexion", "Sign in").
export const getT = (lang: Lang = getLang()) => { const w = wordOf(lang); return (fr: string, en: string) => (lang === "fr" ? fr : w(en)); };
// Date et heure d'Abidjan dans la langue choisie.
export const when = (iso: string, lang: Lang) => new Date(iso).toLocaleString(LOCALES[lang], { timeZone: "Africa/Abidjan", weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hour12: false });
export const onDay = (iso: string, lang: Lang) => new Date(iso).toLocaleDateString(LOCALES[lang], { timeZone: "Africa/Abidjan", weekday: "short", day: "numeric", month: "short" });
