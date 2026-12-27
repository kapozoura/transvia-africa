import { headers } from "next/headers";

// « Chrome sur Android », et la ville approchée donnée par l'hébergeur. L'adresse IP n'est ni lue ni gardée.
export function deviceInfo(): { p_agent: string; p_place: string | null } {
  const h = headers();
  const ua = h.get("user-agent") ?? "";
  const app = /Edg\//.test(ua) ? "Edge" : /OPR\//.test(ua) ? "Opera" : /SamsungBrowser/.test(ua) ? "Samsung Internet" : /Firefox|FxiOS/.test(ua) ? "Firefox" : /Chrome|CriOS/.test(ua) ? "Chrome" : /Safari/.test(ua) ? "Safari" : "Navigateur";
  const on = /iPhone/.test(ua) ? "iPhone" : /iPad/.test(ua) ? "iPad" : /Android/.test(ua) ? "Android" : /Windows/.test(ua) ? "Windows" : /Mac OS/.test(ua) ? "Mac" : /Linux/.test(ua) ? "Linux" : "appareil inconnu";
  let city = h.get("x-vercel-ip-city") ?? "";
  try { city = decodeURIComponent(city); } catch { /* nom laissé tel quel */ }
  return { p_agent: `${app} sur ${on}`, p_place: [city, h.get("x-vercel-ip-country")].filter(Boolean).join(", ") || null };
}
