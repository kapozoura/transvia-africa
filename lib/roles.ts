export const ROLE_LABELS: Record<string, string> = {
  conducteur_covoiturage: "Conducteur Covoiturage",
  chauffeur_vtc: "Chauffeur VTC",
  chauffeur_fret: "Chauffeur Fret (indépendant)",
  flotte_vtc: "Entrepreneur de flotte VTC",
  loueur: "Loueur de véhicules",
  operateur_tp: "Opérateur de transport public",
  compagnie: "Compagnie de transport",
  coursier: "Coursier (moto ou camionnette)",
  point_relais: "Point relais",
  flotte_fret: "Entreprise de transport Fret (flotte)",
  chauffeur_fret_salarie: "Chauffeur Fret salarié",
  chauffeur_autocar: "Chauffeur d'autocar",
};

export const ROLE_STATUS_LABELS: Record<string, string> = {
  en_attente: "En attente de validation",
  actif: "Actif",
  refuse: "Refusé",
  suspendu: "Suspendu",
};

export const fcfa = (n: number | null | undefined) =>
  `${new Intl.NumberFormat("fr-FR").format(n ?? 0)} FCFA`;

// Nombre avec espaces : 45 000
export const nombre = (n: number | null | undefined) => new Intl.NumberFormat("fr-FR").format(n ?? 0);

// Vrai tant que les comptes et les annonces « (essai) » sont en ligne : bandeau sur tout le site. À passer à false après leur effacement.
export const DONNEES_ESSAI = true;

export const configured = () =>
  Boolean(process.env.NEXT_PUBLIC_SUPABASE_URL && process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY);

export const CITIES = ["Abidjan", "Bouaké", "Korhogo", "San Pédro", "Yamoussoukro"];

export const BOOKING_STATUS_LABELS: Record<string, string> = {
  en_attente: "En attente du conducteur",
  confirmee: "Confirmée",
  refusee: "Refusée (remboursée)",
  annulee_passager: "Annulée par vous",
  annulee_conducteur: "Annulée par le conducteur (remboursée)",
  terminee: "Terminée",
};

// Les horaires sont saisis et affichés à l'heure d'Abidjan (GMT).
export const fmtDate = (iso: string) =>
  new Date(iso).toLocaleString("fr-FR", { timeZone: "Africa/Abidjan", dateStyle: "medium", timeStyle: "short" });

export const BUS_BOOKING_LABELS: Record<string, string> = {
  confirme: "Confirmé",
  embarque: "Embarqué",
  arrive: "Arrivé",
  no_show: "Absent au départ",
  annule: "Annulé par vous",
  annule_compagnie: "Annulé par la compagnie (remboursé)",
};
export const BUS_DEPARTURE_LABELS: Record<string, string> = {
  programme: "Programmé", en_route: "En route", termine: "Terminé", annule: "Annulé",
};
// Heure locale d'Abidjan (GMT) pour les champs datetime-local.
export const toIsoZ = (local: string) => (local ? `${local}:00Z` : null);

export const VTC_CATEGORY_LABELS: Record<string, string> = {
  eco: "Éco", standard: "Standard", confort: "Confort", premium: "Premium / VIP", xl: "XL (7 places)", pmr: "Adapté PMR",
};
export const VTC_STATUS_LABELS: Record<string, string> = {
  demande: "Recherche d'un chauffeur…", acceptee: "Chauffeur en route", arrivee: "Chauffeur arrivé",
  en_cours: "Course en cours", terminee: "Terminée", annulee_passager: "Annulée par vous",
  annulee_chauffeur: "Annulée par le chauffeur (remboursé)", expiree: "Aucun chauffeur (remboursé)", programmee: "Chauffeur réservé",
};
export const VTC_LOST_LABELS: Record<string, string> = { declare: "En attente de réponse du chauffeur", retrouve: "Retrouvé", non_trouve: "Pas trouvé", rendu: "Rendu" };
export const VTC_MAINT_LABELS: Record<string, string> = {
  entretien: "Entretien périodique", vidange: "Vidange", pneus: "Pneus", freins: "Freins", controle_technique: "Visite technique", reparation: "Réparation", autre: "Autre",
};
export const routeText = (r: { pickup: string; stops?: string[] | null; dropoff: string }) => [r.pickup, ...(r.stops ?? []), r.dropoff].join(" → ");
export const VTC_ZONES = ["Plateau", "Adjamé", "Cocody", "Riviera", "Angré", "Marcory", "Treichville", "Koumassi", "Port-Bouët", "Yopougon", "Abobo", "Bingerville"];

export const COLIS_STATUS_LABELS: Record<string, string> = {
  enregistre: "Enregistré", depose: "Déposé en gare", en_transit: "En transit",
  arrive: "Arrivé", livre: "Livré", annule: "Annulé (remboursé)",
};
// Où se trouve le colis : plus précis que l'étape.
export const COLIS_PLACE_LABELS: Record<string, string> = {
  expediteur: "chez l'expéditeur", relais_depart: "au point relais de départ", coursier: "avec le coursier", gare_depart: "à la gare de départ", autocar: "dans l'autocar", gare_arrivee: "à la gare d'arrivée", relais_arrivee: "au point relais d'arrivée", destinataire: "remis",
};
export const COLIS_SERVICE_LABELS: Record<string, string> = {
  standard: "Standard", express: "Express", fragile: "Fragile", express_fragile: "Express + Fragile",
};
export const COLIS_TIER_LABELS: Record<string, string> = {
  standard: "Standard (10 %, jusqu'à 50 000 FCFA)", etendue: "Étendue (15 %, jusqu'à 200 000 FCFA)", premium: "Premium (20 %, jusqu'à 1 000 000 FCFA)",
};
export const COLIS_SIZE_LABELS: Record<string, string> = { petit: "Petit (≤ 5 kg)", moyen: "Moyen (≤ 15 kg)", grand: "Grand (≤ 30 kg)" };
export const COLIS_CLAIM_STATUS: Record<string, string> = { ouverte: "En cours d'examen", indemnisee: "Accepté", rejetee: "Non retenu" };
export const COLIS_CLAIM_LABELS: Record<string, string> = { retard: "Retard", perdu: "Colis perdu", endommage: "Endommagé", altere: "Ouvert / altéré" };

export const FRET_TRUCK_LABELS: Record<string, string> = {
  plateau: "Plateau / benne", semi: "Semi-remorque", citerne: "Citerne", grue: "Camion-grue", curage: "Curage / assainissement", porte_char: "Porte-char",
};
export const FRET_CARGO_LABELS: Record<string, string> = {
  denrees: "Denrées alimentaires", btp: "Matériaux BTP", generales: "Marchandises générales", vehicules: "Véhicules",
};
export const FRET_STATUS_LABELS: Record<string, string> = {
  disponible: "En attente d'un chauffeur", acceptee: "Transporteur trouvé : enlèvement à venir", en_cours: "En route", livree: "Livrée", annulee: "Annulée",
};
export const FRET_PHOTO_LABELS: Record<string, string> = { disponible: "avant l'enlèvement", acceptee: "à l'enlèvement", en_cours: "en route", livree: "après la livraison", annulee: "après annulation" };
export const FRET_CLAIM_LABELS: Record<string, string> = {
  absent: "Personne absente au rendez-vous", retard: "Retard important", dommage: "Marchandise abîmée", perte: "Marchandise manquante", refus: "Livraison refusée ou code introuvable", poids: "Poids ou marchandise différents", comportement: "Comportement", autre: "Autre problème",
};
export const FRET_CLAIM_STATUS: Record<string, string> = { ouvert: "En cours d'examen", accepte: "Accepté", rejete: "Non retenu" };


export const RENTAL_KIND_LABELS: Record<string, string> = { voiture: "Voiture", utilitaire: "Utilitaire", camion: "Camion" };
export const RENTAL_LISTING_LABELS: Record<string, string> = { en_validation: "En validation Transvia", publiee: "Publiée", refusee: "Refusée" };
export const RENTAL_STATUS_LABELS: Record<string, string> = {
  demandee: "Demande envoyée : réponse du loueur sous 24 h", acceptee: "Acceptée : véhicule à remettre", en_cours: "En cours",
  litige: "Litige : fonds gelés, décision Transvia en attente", terminee: "Terminée", refusee: "Refusée (remboursée)",
  annulee: "Annulée", expiree: "Sans réponse du loueur (remboursée)",
};
// Date du jour (+ n jours) à Abidjan (GMT), au format des champs « date ».
export const dayPlus = (n: number) => new Date(Date.now() + n * 86400000).toISOString().slice(0, 10);
export const fmtDay = (d: string) => d.split("-").reverse().join("/");

export const TP_MODE_LABELS: Record<string, string> = { bus: "Bus", bateau: "Bateau-bus", minibus: "Minibus / gbaka", metro: "Métro", tramway: "Tramway" };
export const TP_KIND_LABELS: Record<string, string> = { ticket: "Ticket", jour: "Pass journée", semaine: "Pass 7 jours", mois: "Pass 30 jours" };
export const TP_PASS_STATUS_LABELS: Record<string, string> = { valide: "Valable", utilise: "Utilisé", rembourse: "Remboursé", expire: "Expiré" };
export const TP_LINE_STATUS_LABELS: Record<string, string> = { en_validation: "En validation Transvia", publiee: "Publiée", refusee: "Refusée" };
export const fmtTime = (iso: string) => new Date(iso).toLocaleTimeString("fr-FR", { timeZone: "Africa/Abidjan", hour: "2-digit", minute: "2-digit" });
// « dans 6 min », sinon l'heure, précédée du jour si ce n'est pas aujourd'hui.
export const fmtNext = (iso: string) => {
  const min = Math.max(0, Math.round((new Date(iso).getTime() - Date.now()) / 60000));
  if (min < 60) return min === 0 ? "maintenant" : `dans ${min} min`;
  return iso.slice(0, 10) === dayPlus(0) ? fmtTime(iso) : `${new Date(iso).toLocaleDateString("fr-FR", { timeZone: "Africa/Abidjan", weekday: "short" })} ${fmtTime(iso)}`;
};

// Version des conditions acceptée à l'inscription : à changer à chaque modification des textes.
export const TERMS_VERSION = "projet-2026-12-26";
export const BUG_LEVELS: Record<string, string> = { bloque: "Je suis bloqué", genant: "Ça marche mal, mais j'ai pu continuer", idee: "Une idée pour améliorer" };
export const SUPPORT_CATEGORIES: Record<string, string> = {
  compte: "Mon compte ou ma connexion", paiement: "Paiement et Wallet", reservation: "Une réservation, un colis, une course",
  securite: "Sécurité ou comportement", documents: "Mes documents", probleme: "Problème sur le site", autre: "Autre question",
};
export const SUPPORT_STATUS: Record<string, string> = { ouverte: "En attente de notre réponse", repondue: "Réponse reçue", fermee: "Terminée" };

export const INCIDENT_KINDS: Record<string, string> = {
  absent: "La personne n'est pas venue", retard: "Retard important", comportement: "Comportement ou conduite dangereuse", vehicule: "Véhicule non conforme",
  objet_oublie: "Objet oublié", paiement: "Problème de paiement", autre: "Autre problème",
};
export const INCIDENT_STATUS: Record<string, string> = { ouvert: "En cours d'examen", confirme: "Confirmé", rejete: "Non retenu" };
export const ROLE_STATUS: Record<string, string> = { en_attente: "en attente", actif: "actif", refuse: "refusé", suspendu: "suspendu" };

export const WALLET_KINDS: Record<string, string> = {
  recharge: "Recharge", retrait: "Retrait", retrait_simule: "Retrait (simulation)", recharge_simulee: "Recharge (simulation)", paiement: "Paiement", remboursement: "Remboursement", revenu: "Revenu", ajustement_equipe: "Ajustement par l'équipe Transvia", commission: "Commission", entreprise: "Compte entreprise", avantage: "Avantage Transvia", credit_entreprise: "Facture d'entreprise",
};
