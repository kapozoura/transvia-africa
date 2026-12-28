"use server";

import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import { deviceInfo } from "@/lib/device";
import { frError, safeNext } from "@/lib/errors";
import { getT } from "@/lib/i18n";
import { DONNEES_ESSAI, TERMS_VERSION } from "@/lib/roles";
import { createEmailClient } from "@/lib/supabase/email";
import { createClient } from "@/lib/supabase/server";

function back(path: string, message: string): never {
  redirect(`${path}${path.includes("?") ? "&" : "?"}error=${encodeURIComponent(message)}`);
}

// Adresse du site qui a envoyé le formulaire (production ou aperçu) ; Supabase n'accepte que les adresses autorisées.
const origin = () => headers().get("origin") ?? `https://${headers().get("host")}`;

export async function signUp(formData: FormData) {
  const t = getT();
  const next = safeNext(String(formData.get("next") ?? ""), "");      // démarche commencée avant l'inscription
  const here = next ? `/auth/signup?next=${encodeURIComponent(next)}` : "/auth/signup";
  const email = String(formData.get("email") ?? "").trim();
  const password = String(formData.get("password") ?? "");
  const fullName = String(formData.get("full_name") ?? "").trim();
  const phone = String(formData.get("phone") ?? "").trim();
  const city = String(formData.get("city") ?? "").trim();
  if (!email || !fullName) back(here, t("Nom et e-mail obligatoires.", "Name and e-mail are required."));
  if (password.length < 8) back(here, t("Mot de passe : 8 caractères minimum.", "Password: at least 8 characters."));
  if (formData.get("terms") !== "on") back(here, t("Acceptez les conditions d'utilisation pour créer un compte.", "Accept the terms of use to create an account."));
  const src = cookies().get("tv_src")?.value ?? "";                  // lien de campagne ouvert avant l'inscription
  const ref = String(formData.get("ref") ?? "").trim().toUpperCase();  // code de parrainage : un code faux n'empêche pas l'inscription
  // Seuls nom, téléphone, ville, version des conditions et origine passent par les métadonnées : jamais de rôle.
  const { data, error } = await createEmailClient().auth.signUp({
    email,
    password,
    options: { data: { full_name: fullName, phone, city, terms_version: TERMS_VERSION, ...(/^[a-z0-9-]{3,30}$/.test(src) ? { src } : {}), ...(/^[A-Z]{1,8}[0-9]{5}$/.test(ref) ? { ref } : {}) }, emailRedirectTo: `${origin()}/auth/lien` },
  });
  if (error) back(here, frError(error));
  if (next) cookies().set("tv_next", next, { maxAge: 7 * 86400, httpOnly: true, sameSite: "lax", secure: true, path: "/" });
  else cookies().delete("tv_next");
  if (!data.session) redirect(`/auth/login?${next ? `next=${encodeURIComponent(next)}&` : ""}ok=` + encodeURIComponent(t("Compte créé : confirmez votre e-mail puis connectez-vous.", "Account created: confirm your e-mail, then sign in.")));
  // Confirmation d'e-mail désactivée : la session est immédiate, on l'ouvre sur le site.
  await createClient().auth.setSession(data.session);
  redirect(next || (DONNEES_ESSAI ? "/essai" : "/compte"));
}

export async function signIn(formData: FormData) {
  const t = getT();
  const email = String(formData.get("email") ?? "").trim();
  const password = String(formData.get("password") ?? "");
  const next = safeNext(String(formData.get("next") ?? ""));
  const supabase = createClient();
  const { error } = await supabase.auth.signInWithPassword({ email, password });
  if (error) back(`/auth/login?next=${encodeURIComponent(next)}`, error.code === "invalid_credentials" ? t("E-mail ou mot de passe incorrect.", "Wrong e-mail or password.") : frError(error));
  await supabase.rpc("sec_login_note", deviceInfo()); // historique des connexions : un échec ici ne bloque pas l'entrée
  redirect(next);
}

export async function signOut() {
  await createClient().auth.signOut();
  redirect("/");
}

export async function askPasswordReset(formData: FormData) {
  const email = String(formData.get("email") ?? "").trim();
  if (!email) back("/auth/oubli", "Indiquez votre e-mail.");
  const { error } = await createEmailClient().auth.resetPasswordForEmail(email, { redirectTo: `${origin()}/auth/lien` });
  if (error) back("/auth/oubli", frError(error));
  // Même réponse que le compte existe ou non.
  redirect("/auth/login?ok=" + encodeURIComponent("Si un compte existe avec cet e-mail, un lien vient d'être envoyé."));
}

export async function setNewPassword(formData: FormData) {
  const password = String(formData.get("password") ?? "");
  if (password.length < 8) back("/auth/nouveau-mot-de-passe", "Mot de passe : 8 caractères minimum.");
  if (password !== String(formData.get("confirm") ?? "")) back("/auth/nouveau-mot-de-passe", "Les deux mots de passe sont différents.");
  const { error } = await createClient().auth.updateUser({ password });
  if (error) back("/auth/nouveau-mot-de-passe", frError(error));
  redirect("/compte?ok=" + encodeURIComponent("Mot de passe modifié."));
}
