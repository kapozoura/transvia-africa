export type MyTrip = { service: string; id: string; route: string; at: string; state: string; paid_fcfa: number; refunded_fcfa: number };
const HREF: Record<string, string> = { covoiturage: "/covoiturage/reservations", vtc: "/vtc", colis: "/colis", fret: "/fret", location: "/location/mes-locations", transports: "/transports/titres" };
export const tripHref = (x: MyTrip) => (x.service === "autocar" ? `/autocar/billets/${x.id}` : HREF[x.service]);
