// Fond de carte OpenStreetMap. Pour un gros trafic, remplacer cette adresse par celle d'un fournisseur payant : rien d'autre à changer.
export const TILES = (z: number, x: number, y: number) => `https://tile.openstreetmap.org/${z}/${x}/${y}.png`;
export type Point = { lat: number; lon: number };
export type Spot = Partial<Point> & { ride_id: string; side: "depart" | "arrivee"; note: string };

// Centres des quartiers, les mêmes que dans la base (vtc_zones).
export const ZONES: Record<string, Point> = {
  Plateau: { lat: 5.3197, lon: -4.0161 }, Adjamé: { lat: 5.36, lon: -4.023 }, Cocody: { lat: 5.354, lon: -3.987 }, Riviera: { lat: 5.338, lon: -3.956 }, Angré: { lat: 5.398, lon: -3.996 }, Marcory: { lat: 5.303, lon: -3.993 },
  Treichville: { lat: 5.297, lon: -4.012 }, Koumassi: { lat: 5.29, lon: -3.95 }, "Port-Bouët": { lat: 5.254, lon: -3.93 }, Yopougon: { lat: 5.34, lon: -4.087 }, Abobo: { lat: 5.42, lon: -4.02 }, Bingerville: { lat: 5.355, lon: -3.887 },
};
// Centres des villes, les mêmes que dans la base (cities).
export const VILLES: Record<string, Point> = {
  Abidjan: { lat: 5.345, lon: -4.024 }, Bouaké: { lat: 7.69, lon: -5.03 }, Korhogo: { lat: 9.458, lon: -5.63 }, "San Pédro": { lat: 4.748, lon: -6.636 }, Yamoussoukro: { lat: 6.82, lon: -5.277 },
  Dakar: { lat: 14.716, lon: -17.467 }, "Saint-Louis": { lat: 16.018, lon: -16.49 }, Thiès: { lat: 14.791, lon: -16.926 }, Bamako: { lat: 12.639, lon: -8.003 }, Ségou: { lat: 13.431, lon: -6.216 }, Sikasso: { lat: 11.317, lon: -5.667 },
  Ouagadougou: { lat: 12.371, lon: -1.52 }, "Bobo-Dioulasso": { lat: 11.177, lon: -4.298 }, Koudougou: { lat: 12.253, lon: -2.363 }, Accra: { lat: 5.604, lon: -0.187 }, Kumasi: { lat: 6.688, lon: -1.624 }, Takoradi: { lat: 4.898, lon: -1.76 },
  Conakry: { lat: 9.6, lon: -13.62 }, Kankan: { lat: 10.385, lon: -9.306 }, Kindia: { lat: 10.057, lon: -12.866 },
};
const rad = (d: number) => (d * Math.PI) / 180;
export const crowKm = (a: Point, b: Point) => 2 * 6371 * Math.asin(Math.min(1, Math.sqrt(Math.sin(rad(b.lat - a.lat) / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lon - a.lon) / 2) ** 2)));
// Même règle que vtc_spot_ok dans la base, pour prévenir tout de suite.
export const inZone = (zone: string, p: Point) => { const km = ZONES[zone] ? crowKm(ZONES[zone], p) : 99; return km <= 8 && km <= Math.min(...Object.values(ZONES).map((z) => crowKm(z, p))) + 2; };

// Même règle que point_check dans la base.
export const inCity = (city: string, p: Point) => !!VILLES[city] && crowKm(VILLES[city], p) <= 40;
export type Place = { object_id: string; lat: number | null; lon: number | null; note: string; by_recipient: boolean };

// Projection Web Mercator : position en pixels sur le monde entier au zoom z.
export const toPx = (p: Point, z: number) => { const n = 256 * 2 ** z, s = Math.sin(rad(p.lat)); return { x: ((p.lon + 180) / 360) * n, y: (0.5 - Math.log((1 + s) / (1 - s)) / (4 * Math.PI)) * n }; };
export const toPoint = (x: number, y: number, z: number): Point => { const n = 256 * 2 ** z; return { lon: (x / n) * 360 - 180, lat: (Math.atan(Math.sinh(Math.PI * (1 - (2 * y) / n))) * 180) / Math.PI }; };
// Plus grand zoom où les deux points tiennent dans une petite carte, sur un téléphone étroit.
export const fitZoom = (a: Point, b: Point) => { for (let z = 17; z > 11; z--) { const p = toPx(a, z), q = toPx(b, z); if (Math.abs(p.x - q.x) < 200 && Math.abs(p.y - q.y) < 150) return z; } return 11; };
export const googleLink = (p: Point) => `https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lon}&travelmode=driving`;
export const wazeLink = (p: Point) => `https://waze.com/ul?ll=${p.lat},${p.lon}&navigate=yes`;
