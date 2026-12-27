// Une couleur et une icône par service, utilisées partout. Texte blanc lisible sur chaque couleur (contraste de 4,5 au moins).
export type Service = { key: string; href: string; color: string; fr: string; en: string; textFr: string; textEn: string };
export const SERVICES: Service[] = [
  { key: "covoiturage", href: "/covoiturage", color: "#1F7A4D", fr: "Covoiturage", en: "Carpool", textFr: "Partager un trajet entre villes", textEn: "Share a ride between cities" },
  { key: "autocar", href: "/autocar", color: "#1D5FBF", fr: "Autocar", en: "Coach", textFr: "Réserver un siège auprès d'une compagnie", textEn: "Book a seat with a coach company" },
  { key: "vtc", href: "/vtc", color: "#4B3F9E", fr: "VTC", en: "City ride", textFr: "Commander une course à Abidjan", textEn: "Order a car in Abidjan" },
  { key: "colis", href: "/colis", color: "#A84B00", fr: "Colis", en: "Parcels", textFr: "Envoyer jusqu'à 30 kg par autocar", textEn: "Send up to 30 kg by coach" },
  { key: "fret", href: "/fret", color: "#A13226", fr: "Fret", en: "Freight", textFr: "Transporter 500 kg et plus par camion", textEn: "Move 500 kg or more by truck" },
  { key: "location", href: "/location", color: "#0F6B65", fr: "Location", en: "Car rental", textFr: "Louer ou mettre en location un véhicule", textEn: "Rent a vehicle, or rent out yours" },
  { key: "transports", href: "/transports", color: "#7A3A9C", fr: "Transports publics", en: "Public transport", textFr: "Horaires, itinéraires et tickets", textEn: "Timetables, routes and tickets" },
];
export const serviceOf = (path: string) => SERVICES.find((s) => path === s.href || path.startsWith(`${s.href}/`));
