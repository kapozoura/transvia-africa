// Numéro de la version publiée, donné par Vercel. Vide en local : rien n'est comparé.
export const VERSION = process.env.VERCEL_GIT_COMMIT_SHA?.slice(0, 12) ?? "";
