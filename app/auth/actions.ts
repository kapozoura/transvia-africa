"use server";

import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import { frError, safeNext } from "@/lib/errors";
import { createClient } from "@/lib/supabase/server";

function back(path: string, message: string): never {
  redirect(`${path}${path.includes("?") ? "&" : "?"}error=${encodeURIComponent(message)}`);
}

// Adresse du site qui a envoyé le formulaire (production ou aperçu) ; Supabase n'accepte que les adresses autorisées.
const origin = () => headers().get("origin") ?? `https://${headers().get("host")}`;

export async function signUp(formData: FormData) {
  const email = String(formData.get("email") ?? "").trim();
  const password = String(formData.get("password") ?? "");
  const fullName = String(formData.get("full_name") ?? "").trim();
  const phone = String(formData.get("phone") ?? "").trim();
  const city = String(formData.get("city") ?? "").trim();
  if (!email || !fullName) back("/auth/signup", "Nom et e-mail obligatoires.");
  if (password.length < 8) back("/auth/signup", "Mot de passe : 8 caractères minimum.");
  // Seuls nom, téléphone et ville passent par les métadonnées : jamais de rôle.
  const { data, error } = await createClient().auth.signUp({
    email,
    password,
    options: { data: { full_name: fullName, phone, city }, emailRedirectTo: `${origin()}/auth/callback` },
  });
  if (error) back("/auth/signup", frError(error));
  if (!data.session) redirect("/auth/login?ok=" + encodeURIComponent("Compte créé : confirmez votre e-mail puis connectez-vous."));
  redirect("/compte");
}

export async function signIn(formData: FormData) {
  const email = String(formData.get("email") ?? "").trim();
  const password = String(formData.get("password") ?? "");
  const next = safeNext(String(formData.get("next") ?? ""));
  const { error } = await createClient().auth.signInWithPassword({ email, password });
  if (error) back(`/auth/login?next=${encodeURIComponent(next)}`, error.code === "invalid_credentials" ? "E-mail ou mot de passe incorrect." : frError(error));
  redirect(next);
}

export async function signOut() {
  await createClient().auth.signOut();
  redirect("/");
}

export async function askPasswordReset(formData: FormData) {
  const email = String(formData.get("email") ?? "").trim();
  if (!email) back("/auth/oubli", "Indiquez votre e-mail.");
  // Si le lien revient sur l'accueil, ce repère permet quand même d'ouvrir la bonne page.
  cookies().set("transvia_next", "/auth/nouveau-mot-de-passe", { httpOnly: true, sameSite: "lax", secure: process.env.NODE_ENV === "production", maxAge: 3600, path: "/" });
  const { error } = await createClient().auth.resetPasswordForEmail(email, { redirectTo: `${origin()}/auth/callback?next=/auth/nouveau-mot-de-passe` });
  if (error) back("/auth/oubli", frError(error));
  // Même réponse que le compte existe ou non.
  redirect("/auth/login?ok=" + encodeURIComponent("Si un compte existe avec cet e-mail, un lien vient d'être envoyé. Ouvrez-le sur ce même appareil."));
}

export async function setNewPassword(formData: FormData) {
  const password = String(formData.get("password") ?? "");
  if (password.length < 8) back("/auth/nouveau-mot-de-passe", "Mot de passe : 8 caractères minimum.");
  if (password !== String(formData.get("confirm") ?? "")) back("/auth/nouveau-mot-de-passe", "Les deux mots de passe sont différents.");
  const { error } = await createClient().auth.updateUser({ password });
  if (error) back("/auth/nouveau-mot-de-passe", frError(error));
  redirect("/compte?ok=" + encodeURIComponent("Mot de passe modifié."));
}
