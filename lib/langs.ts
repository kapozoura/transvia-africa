// Langues du site. Un texte sans traduction s'affiche en anglais.
export type Lang = "fr" | "en" | "es" | "pt" | "ar" | "zh" | "ru";
export const LANGS: [Lang, string][] = [["fr", "Français"], ["en", "English"], ["es", "Español"], ["pt", "Português"], ["ar", "العربية"], ["zh", "中文"], ["ru", "Русский"]];
// Dates : calendrier grégorien et chiffres européens partout, y compris en arabe, pour rester lisibles sur un billet.
export const LOCALES: Record<Lang, string> = { fr: "fr-FR", en: "en-GB", es: "es-ES", pt: "pt-PT", ar: "ar-u-ca-gregory-nu-latn", zh: "zh-CN", ru: "ru-RU" };
export const isLang = (v: unknown): v is Lang => LANGS.some(([k]) => k === v);
export const dirOf = (lang: Lang) => (lang === "ar" ? "rtl" : "ltr");
export type Words = Record<string, string>;
