import { createClient } from "@/lib/supabase/server";

export type Favorite = { id: string; kind: "personne" | "adresse"; name: string; phone: string | null; city: string | null; zone: string | null; address: string | null; landmark: string | null };
export const getFavorites = async () => ((await createClient().from("favorites").select("id, kind, name, phone, city, zone, address, landmark").order("name")).data ?? []) as Favorite[];
