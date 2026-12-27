import { cookies } from "next/headers";

export type Lang = "fr" | "en";
export const LANG_COOKIE = "tv_lang";
export const getLang = (): Lang => (cookies().get(LANG_COOKIE)?.value === "en" ? "en" : "fr");
// Les deux textes sont écrits côte à côte : t("Connexion", "Sign in").
export const getT = (lang: Lang = getLang()) => (fr: string, en: string) => (lang === "en" ? en : fr);
// Date et heure d'Abidjan dans la langue choisie.
export const when = (iso: string, lang: Lang) => new Date(iso).toLocaleString(lang === "en" ? "en-GB" : "fr-FR", { timeZone: "Africa/Abidjan", weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });
export const onDay = (iso: string, lang: Lang) => new Date(iso).toLocaleDateString(lang === "en" ? "en-GB" : "fr-FR", { timeZone: "Africa/Abidjan", weekday: "short", day: "numeric", month: "short" });
