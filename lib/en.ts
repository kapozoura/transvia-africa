// Traductions anglaises des libellés et des messages affichés sur les pages de réservation. Un texte absent reste en français.
const LABELS: Record<string, string> = {
  // Alertes de l'appareil
  "Les alertes ne sont pas encore prêtes : réessayez dans une minute": "Alerts are not ready yet: try again in a minute", "Cet appareil n'a pas pu activer les alertes : réessayez, ou utilisez un autre navigateur": "This device could not turn on alerts: try again, or use another browser", "Cet appareil ne permet pas les alertes": "This device does not support alerts", "Activez d'abord les alertes sur cet appareil": "First turn on alerts on this device", "Attendez 30 secondes avant un nouvel essai": "Wait 30 seconds before another test",
  // Lieu exact d'une course VTC
  "Merci : le lieu est enregistré. Le coursier le verra.": "Thank you: the place is saved. The courier will see it.", "Ce lien n'est plus valable": "This link is no longer valid", "Trop de changements : appelez l'expéditeur": "Too many changes: call the sender", "Placez le repère sur la carte ou écrivez une indication": "Place the pin on the map or write a hint", "Lieu exact enregistré : le coursier le verra.": "Exact place saved: the courier will see it.", "Point de rencontre placé sur la carte : les passagers le verront.": "Meeting point placed on the map: passengers will see it.", "Point de rencontre retiré de la carte.": "Meeting point removed from the map.", "Un point relais a déjà son adresse": "A pick-up point already has its address", "Ce trajet est fini : le lieu ne change plus": "This trip is over: the place can no longer change", "Lieu exact effacé.": "Exact place removed.", "Lieu exact enregistré : le chauffeur de la course le verra.": "Exact place saved: the ride's driver will see it.", "Course réservée et payée, mais le lieu exact n'a pas été enregistré : ajoutez-le ci-dessous.": "Ride booked and paid, but the exact place was not saved: add it below.", "La course a démarré : le départ ne change plus": "The ride has started: the pick-up can no longer change", "Cette course est finie": "This ride is over", "Point invalide": "Invalid point",
  // Statuts
  "En attente du conducteur": "Waiting for the driver", "Confirmée": "Confirmed", "Refusée (remboursée)": "Declined (refunded)", "Annulée par vous": "Cancelled by you", "Annulée par le conducteur (remboursée)": "Cancelled by the driver (refunded)", "Terminée": "Completed",
  "Confirmé": "Confirmed", "Embarqué": "Boarded", "Arrivé": "Arrived", "Absent au départ": "Missed departure", "Annulé par vous": "Cancelled by you", "Annulé par la compagnie (remboursé)": "Cancelled by the company (refunded)",
  "Recherche d'un chauffeur…": "Looking for a driver…", "Chauffeur en route": "Driver on the way", "Chauffeur arrivé": "Driver has arrived", "Course en cours": "Ride in progress", "Annulée par le chauffeur (remboursé)": "Cancelled by the driver (refunded)", "Aucun chauffeur (remboursé)": "No driver (refunded)", "Chauffeur réservé": "Driver booked",
  "En attente de réponse du chauffeur": "Waiting for the driver's answer", "Retrouvé": "Found", "Pas trouvé": "Not found", "Rendu": "Returned",
  "Enregistré": "Registered", "Déposé en gare": "Dropped at the station", "En transit": "In transit", "Livré": "Delivered", "Annulé (remboursé)": "Cancelled (refunded)",
  "En attente d'un chauffeur": "Waiting for a carrier", "Transporteur trouvé : enlèvement à venir": "Carrier found: pick-up to come", "En route": "On the way", "Livrée": "Delivered", "Annulée": "Cancelled",
  "En cours d'examen": "Under review", "Accepté": "Accepted", "Non retenu": "Not accepted",
  "Demande envoyée : réponse du loueur sous 24 h": "Request sent: the owner answers within 24 h", "Acceptée : véhicule à remettre": "Accepted: vehicle to be handed over", "En cours": "In progress", "Litige : fonds gelés, décision Transvia en attente": "Dispute: money frozen, waiting for Transvia's decision", "Sans réponse du loueur (remboursée)": "No answer from the owner (refunded)",
  "Valable": "Valid", "Utilisé": "Used", "Remboursé": "Refunded", "Expiré": "Expired",
  // Lieux et étapes d'un colis
  "chez l'expéditeur": "with the sender", "au point relais de départ": "at the departure pick-up point", "avec le coursier": "with the courier", "à la gare de départ": "at the departure station", "dans l'autocar": "on the coach", "à la gare d'arrivée": "at the arrival station", "au point relais d'arrivée": "at the arrival pick-up point", "remis": "handed over",
  "à venir": "to come", "recherche d'un coursier": "looking for a courier", "coursier trouvé": "courier found", "colis chez le coursier": "with the courier", "retour en gare": "back to the station", "terminé": "done", "non livré": "not delivered", "annulé": "cancelled",
  "Destinataire absent": "Recipient not there", "Destinataire injoignable": "Recipient could not be reached", "Adresse introuvable": "Address not found", "Colis refusé": "Parcel refused",
  "avant l'enlèvement": "before pick-up", "à l'enlèvement": "at pick-up", "en route": "on the way", "après la livraison": "after delivery", "après annulation": "after cancellation",
  // Choix des formulaires
  "Éco": "Eco", "Confort": "Comfort", "XL (7 places)": "XL (7 seats)", "Adapté PMR": "Wheelchair accessible",
  "Petit (≤ 5 kg)": "Small (≤ 5 kg)", "Moyen (≤ 15 kg)": "Medium (≤ 15 kg)", "Grand (≤ 30 kg)": "Large (≤ 30 kg)",
  "Standard (10 %, jusqu'à 50 000 FCFA)": "Standard (10%, up to 50,000 FCFA)", "Étendue (15 %, jusqu'à 200 000 FCFA)": "Extended (15%, up to 200,000 FCFA)", "Premium (20 %, jusqu'à 1 000 000 FCFA)": "Premium (20%, up to 1,000,000 FCFA)",
  "Express + Fragile": "Express + Fragile", "Retard": "Delay", "Colis perdu": "Parcel lost", "Endommagé": "Damaged", "Ouvert / altéré": "Opened / altered",
  "Plateau / benne": "Flatbed / tipper", "Semi-remorque": "Semi-trailer", "Citerne": "Tanker", "Camion-grue": "Crane truck", "Curage / assainissement": "Drain cleaning", "Porte-char": "Low loader",
  "Denrées alimentaires": "Food", "Matériaux BTP": "Building materials", "Marchandises générales": "General goods", "Véhicules": "Vehicles",
  "Personne absente au rendez-vous": "Nobody at the meeting point", "Retard important": "Long delay", "Marchandise abîmée": "Goods damaged", "Marchandise manquante": "Goods missing", "Livraison refusée ou code introuvable": "Delivery refused or code missing", "Poids ou marchandise différents": "Different weight or goods", "Comportement": "Behaviour", "Autre problème": "Other problem",
  "Voiture": "Car", "Utilitaire": "Van", "Camion": "Truck", "Bateau-bus": "Water bus", "Minibus / gbaka": "Minibus / gbaka", "Métro": "Metro", "Tramway": "Tram",
  "Pass journée": "Day pass", "Pass 7 jours": "7-day pass", "Pass 30 jours": "30-day pass",
  "Climatisation": "Air conditioning", "Musique": "Music", "On discute": "Happy to chat", "Recharge téléphone": "Phone charging", "Animaux acceptés": "Pets allowed", "Non-fumeur": "Non-smoking", "Accès fauteuil roulant": "Wheelchair access", "Siège enfant": "Child seat", "Fauteuil roulant": "Wheelchair", "Animal": "Pet",
  "Petit (sac à dos)": "Small (backpack)", "Moyen (valise cabine)": "Medium (cabin bag)", "Grand (grosse valise)": "Large (big suitcase)", "Entreprise": "Company", "Événement": "Event", "Domicile-travail": "Commute", "Groupe privé": "Private group",
  "Chercher": "Search", "Mes réservations": "My bookings", "Conducteur": "Driver", "Groupes": "Groups", "Expédier": "Send", "Chauffeur": "Driver", "Flotte de camions": "Truck fleet", "Compte entreprise": "Company account",
  // Messages après une action
  "Billet confirmé, payé par votre Wallet. L'argent est gardé jusqu'à l'arrivée.": "Ticket confirmed and paid with your Wallet. The money is held until arrival.",
  "Billet modifié : voici vos nouveaux QR codes.": "Ticket changed: here are your new QR codes.", "Merci pour votre note.": "Thank you for your rating.", "Choisissez au moins un siège.": "Choose at least one seat.",
  "Demande envoyée. Le montant est en séquestre : il vous est rendu si le loueur refuse ou ne répond pas sous 24 h.": "Request sent. The money is held: you get it back if the owner declines or does not answer within 24 h.",
  "Retour déclaré. Le loueur a 48 h pour confirmer ou signaler un problème ; ensuite votre caution est rendue.": "Return declared. The owner has 48 h to confirm or report a problem; then your deposit is returned.",
  "Problème signalé. Les fonds sont gelés jusqu'à la décision de l'équipe Transvia.": "Problem reported. The money is frozen until the Transvia team decides.",
  "Colis annulé et remboursé.": "Parcel cancelled and refunded.", "Adresse et créneau modifiés.": "Address and time slot changed.", "Réclamation enregistrée : l'équipe Transvia va l'instruire.": "Claim registered: the Transvia team will review it.",
  // Rôles, pièces et mouvements
  "Conducteur Covoiturage": "Carpool driver", "Chauffeur VTC": "City ride driver", "Chauffeur Fret (indépendant)": "Freight driver (independent)", "Entrepreneur de flotte VTC": "City ride fleet owner", "Loueur de véhicules": "Vehicle rental owner", "Opérateur de transport public": "Public transport operator", "Compagnie de transport": "Coach company", "Coursier (moto ou camionnette)": "Courier (motorbike or van)", "Point relais": "Pick-up point", "Entreprise de transport Fret (flotte)": "Freight company (fleet)", "Chauffeur Fret salarié": "Employed freight driver",
  "En attente de validation": "Waiting for approval", "Actif": "Active", "Refusé": "Declined", "Suspendu": "Suspended",
  "en attente": "pending", "actif": "active", "refusé": "declined", "suspendu": "suspended", "ouvert": "open", "Agent de gare": "Station agent", "Chauffeur d'autocar": "Coach driver", "Certificat médical": "Medical certificate",
  "Pièce d'identité (recto)": "ID (front)", "Pièce d'identité (verso)": "ID (back)", "Assurance": "Insurance", "Permis C": "Licence C", "Carte grise": "Vehicle registration", "Carte grise du camion": "Truck registration", "Assurance marchandises": "Goods insurance", "Registre de commerce": "Business registration", "Licence de transport": "Transport licence", "Documents du véhicule": "Vehicle documents", "Visite technique": "Technical inspection", "Assurance de flotte": "Fleet insurance", "Permis de conduire": "Driving licence", "Assurance passagers": "Passenger insurance", "Autorisation de l'autorité": "Authority permit",
  "Billet": "Ticket",
  "Côte d'Ivoire": "Côte d’Ivoire", "Sénégal": "Senegal", "Mali": "Mali", "Burkina Faso": "Burkina Faso", "Ghana": "Ghana", "Guinée": "Guinea",
  "Urgences": "Emergency", "Police": "Police", "Gendarmerie": "Gendarmerie", "Pompiers": "Fire", "Ambulance": "Ambulance",
  "Bagage": "Bag",
  "Autre question": "Other question",
  "Facture d'entreprise": "Company invoice",
  "Recharge (simulation)": "Top-up (simulation)", "Paiement": "Payment", "Remboursement": "Refund", "Revenu": "Income", "Ajustement par l'équipe Transvia": "Adjustment by the Transvia team", "Avantage Transvia": "Transvia reward",
  "Application en général": "The app in general", "Covoiturage": "Carpool", "Autocar": "Coach", "VTC": "City ride", "Colis": "Parcels", "Fret": "Freight", "Location": "Car rental", "Transports publics": "Public transport", "Autre": "Other", "Nouvelle": "New", "À l'étude": "Being studied", "Prévue": "Planned", "Faite": "Done", "Non retenue": "Not selected",
  "Vos informations sont à jour.": "Your details are up to date.", "Pièce d'identité envoyée : elle sera examinée par l'équipe Transvia.": "ID sent: the Transvia team will check it.", "Demande envoyée : l'équipe Transvia va la valider.": "Request sent: the Transvia team will review it.", "Recharge simulée effectuée (aucun vrai paiement).": "Simulated top-up done (no real payment).", "Contact ajouté.": "Contact added.", "Contact retiré.": "Contact removed.", "Lien créé : envoyez-le à un proche.": "Link created: send it to someone.", "Partage arrêté : le lien ne marche plus.": "Sharing stopped: the link no longer works.", "Mot de passe modifié.": "Password changed.",
  "Merci ! Votre idée est envoyée à l'équipe Transvia.": "Thank you! Your idea was sent to the Transvia team.", "Objet déclaré : la compagnie est prévenue.": "Item reported: the company has been told.", "Appareil déconnecté.": "Device signed out.", "Aucun autre appareil connecté.": "No other device signed in.", "Code PIN enregistré : il sera demandé avant chaque paiement.": "PIN saved: it will be asked before each payment.", "Code PIN retiré.": "PIN turned off.", "Les deux codes sont différents.": "The two PINs are different.",
  "C'est programmé. Chaque course sera réservée et payée 48 heures avant.": "Scheduled. Each ride will be booked and paid 48 hours before.", "Arrêté.": "Stopped.",
  // Refus de la base
  "Code PIN demandé : saisissez-le, puis recommencez": "PIN needed: enter it and try again", "Code trop facile à deviner : évitez 0000 ou 1234": "PIN too easy to guess: avoid 0000 or 1234", "Le code PIN a de 4 à 6 chiffres": "The PIN has 4 to 6 digits", "Trop de codes faux : réessayez dans 15 min": "Too many wrong PINs: try again in 15 min", "Choisissez au moins un jour de la semaine": "Choose at least one day of the week", "Aucun de ces jours ne tombe entre ces deux dates": "None of these days falls between the two dates",
  "Compte bloqué": "Account blocked", "Départ indisponible": "Departure not available", "Départ introuvable": "Departure not found", "Ce départ est déjà passé": "This departure has already left", "Choisissez de 1 à 4 sièges": "Choose 1 to 4 seats", "Billet introuvable": "Ticket not found",
  "Vous avez déjà noté ce voyage": "You have already rated this trip", "Pas de numéro, d'adresse ni de lien dans ce message": "No phone number, address or link in this message",
  "Vous avez déjà une course en cours": "You already have a ride in progress", "Téléphone du destinataire invalide (10 chiffres)": "Invalid recipient phone (10 digits)", "Le dépôt ferme 1 h avant le départ": "Drop-off closes 1 h before departure",
  "Vous devez certifier que le colis ne contient aucun produit interdit": "You must certify that the parcel contains nothing forbidden", "Capacité colis de ce départ atteinte": "No parcel space left on this departure",
  "Véhicule indisponible": "Vehicle not available", "Véhicule déjà réservé sur ces dates": "Vehicle already booked on these dates", "Dates invalides": "Invalid dates", "Location de 30 jours maximum": "30-day rental maximum", "Le tarif a changé : relancez la recherche": "The price has changed: search again",
  "Identité à vérifier : envoyez votre pièce depuis Mon compte avant de louer": "Identity to be checked: send your ID from My account before renting", "Solde Wallet insuffisant.": "Not enough money in your Wallet.",
  "Code promo inconnu": "Unknown promo code", "Ce code promo est terminé": "This promo code has ended", "Ce code promo ne marche pas pour ce service": "This promo code does not work for this service", "Vous avez déjà utilisé ce code promo": "You have already used this promo code", "Ce code promo est réservé au premier achat": "This promo code is for a first purchase only",
  "Un code promo s'utilise pour un seul trajet ou un seul colis à la fois": "A promo code works for one trip or one parcel at a time", "Un code promo ne s'utilise pas avec un achat payé par l'entreprise : choisissez l'un ou l'autre.": "A promo code cannot be used with a purchase paid by the company: choose one or the other.",
  "Une valeur du formulaire est invalide : vérifiez les champs.": "A value in the form is invalid: check the fields.", "Un problème technique est survenu : réessayez dans un instant.": "Something went wrong: try again in a moment.", "Session expirée : reconnectez-vous.": "Session expired: sign in again.",
  "VTC réservé et payé par votre Wallet : nous cherchons un chauffeur et vous prévenons.": "Ride booked and paid with your Wallet: we are looking for a driver and will notify you.",
  "Trop tard pour réserver ce VTC à l'avance : commandez une course maintenant depuis la page VTC": "Too late to book this ride in advance: order one now from the city ride page", "Vous êtes dans le même quartier que la gare : le VTC n'est pas utile": "You are in the same area as the station: no ride needed", "Vous avez déjà un VTC pour ce trajet": "You already have a ride for this trip",
  "Solde insuffisant": "Not enough money", "Les recharges et retraits sont fermés pour le moment": "Top-ups and withdrawals are closed for now", "Choisissez Wave, Orange Money ou MTN": "Choose Wave, Orange Money or MTN", "Montant de 500 à 500 000 FCFA": "Amount from 500 to 500,000 FCFA",
  "Numéro ivoirien à 10 chiffres, qui commence par 01, 05 ou 07": "Ivorian number with 10 digits, starting with 01, 05 or 07", "Trois recharges sont déjà en cours : terminez-les ou attendez 30 minutes": "Three top-ups are already under way: finish them or wait 30 minutes", "Vingt recharges par jour au plus": "Twenty top-ups per day at most",
  "Plafond de 200 000 FCFA par mois : faites vérifier votre identité pour l'augmenter": "Limit of 200,000 FCFA per month: get your identity verified to raise it", "Plafond de 2 000 000 FCFA de recharges par mois": "Limit of 2,000,000 FCFA of top-ups per month",
  "Cette voiture appartient à une vraie personne : avec l'identité d'essai, choisissez une annonce « (essai) »": "This car belongs to a real person: with the test identity, choose a listing marked “(essai)”", "Un autocar est en route : terminez d'abord ce départ": "A coach is on the road: finish this departure first", "Les voyageurs fictifs ne répondent pas : réessayez dans quelques minutes": "The fictitious travellers are not answering: try again in a few minutes", "Espace d'essai ouvert.": "Test space opened.", "Espace d'essai fermé.": "Test space closed.", "Vous avez déjà ce métier, ou une demande en cours": "You already have this job, or a request in progress", "Cet espace d'essai n'est pas ouvert": "This test space is not open", "Terminez ou annulez d'abord ce qui est en cours": "Finish or cancel what is in progress first", "Espace d'essai : seulement avec des clients fictifs": "Test space: only with fictitious customers", "Identité d'essai activée.": "Test identity turned on.", "La période d'essai est terminée": "The test period is over", "Votre identité est déjà vérifiée": "Your identity is already verified",
  "Faites vérifier votre identité avant de retirer de l'argent": "Get your identity verified before withdrawing money", "Retrait de 1 000 FCFA au moins": "Withdrawal of at least 1,000 FCFA", "Un million de FCFA de retraits par jour au plus": "One million FCFA of withdrawals per day at most",
  "Ce retrait ne peut plus être annulé": "This withdrawal can no longer be cancelled", "Retrait annulé : l'argent est de retour sur votre Wallet.": "Withdrawal cancelled: the money is back in your Wallet.", "Ce paiement d'essai n'attend plus de réponse": "This test payment no longer needs an answer",
  "Paiement refusé sur le téléphone": "Payment refused on the phone", "Ce numéro n'a pas de compte": "This number has no account", "Paiement refusé": "Payment refused", "Refusé par l'opérateur": "Refused by the operator", "Opérateur injoignable : rien n'a été pris": "Operator unreachable: nothing was taken",
  "Recharge": "Top-up", "Retrait": "Withdrawal", "Retrait (simulation)": "Withdrawal (simulation)",
  "Je suis bloqué": "I am stuck", "Ça marche mal, mais j'ai pu continuer": "It works badly, but I could go on", "Une idée pour améliorer": "An idea for improvement", "Problème sur le site": "Problem on the site",
  "Dites-nous si vous êtes bloqué": "Tell us whether you are stuck", "Capture introuvable : recommencez l'envoi": "Screenshot not found: send it again",
  "Démarche retirée de votre liste.": "Application removed from your list.",
  "C'est noté : nous vous préviendrons.": "Noted: we will tell you.", "Recherche retirée.": "Search removed.", "10 recherches au plus : retirez-en une": "10 searches at most: remove one", "Choisissez une date dans les 6 mois": "Choose a date within 6 months", "Choisissez une ville de la liste": "Choose a city from the list",
  "Favori enregistré.": "Favourite saved.", "Favori retiré.": "Favourite removed.", "Ce favori est déjà enregistré": "This favourite is already saved", "Trente favoris au maximum : retirez-en un d'abord": "30 favourites maximum: remove one first", "Numéro de téléphone invalide": "Invalid phone number", "Indiquez le quartier": "Enter the area",
  "Titre acheté. Montrez son QR code au contrôleur.": "Ticket bought. Show its QR code to the inspector.",
  "La recherche n'a pas abouti : réessayez.": "The search did not work: try again.",
};
const PATTERNS: [RegExp, string][] = [
  [/^Ce point est trop loin de la ville : (.+)$/, "This point is too far from $1"],
  [/^Ce point est trop loin du quartier (.+?) : le prix ne serait plus le bon$/, "This point is too far from the $1 area: the price would no longer be right"],
  [/^Le siège (\d+) vient d'être pris : choisissez-en un autre$/, "Seat $1 has just been taken: choose another one"],
  [/^Le siège (\d+) vient d'être réservé$/, "Seat $1 has just been booked"],
  [/^Le siège (\d+) est en cours de réservation par une autre personne$/, "Seat $1 is being booked by someone else"],
  [/^Solde Wallet insuffisant : il faut (.+?) FCFA(.*)$/, "Not enough money in your Wallet: $1 FCFA needed"],
  [/^Billet annulé\. Remboursement : (.+)\.$/, "Ticket cancelled. Refund: $1."],
  [/^Valeur déclarée de 1 000 à (.+) FCFA pour cette formule$/, "Declared value from 1,000 to $1 FCFA for this cover"],
  [/^Location annulée\. (.+) rendus au locataire, caution comprise\.$/, "Rental cancelled. $1 returned to the renter, deposit included."],
  [/^C'est noté : passage en gare\. (.+) rendus sur votre Wallet\.$/, "Done: station instead. $1 returned to your Wallet."],
  [/^C'est réservé avec votre code promo : (.+) payés, (.+) offerts\.$/, "Booked with your promo code: $1 paid, $2 off."],
  [/^C'est réservé : (.+) payés par votre entreprise\.$/, "Booked: $1 paid by your company."],
  [/^Colis enregistré et payé\. (.+)$/, "Parcel registered and paid. $1"],
  [/^(\d+) colis enregistrés et payés\. (.+)$/, "$1 parcels registered and paid. $2"],
  [/^Code PIN faux : il reste (\d) essai\(s\)$/, "Wrong PIN: $1 try(ies) left"],
  [/^Trop de codes faux : réessayez dans (\d+) min$/, "Too many wrong PINs: try again in $1 min"],
  [/^C'est programmé\. (\d+) course\(s\) déjà réservée\(s\) et payée\(s\)\.$/, "Scheduled. $1 ride(s) already booked and paid."],
  [/^Colis (\d) : (.+)$/, "Parcel $1: $2"],
];
const TAILS: Record<string, string> = {
  "Nous cherchons un coursier : vous serez prévenu.": "We are looking for a courier: we will notify you.", "Déposez-le au point relais choisi.": "Drop it at the pick-up point you chose.", "Déposez-le en gare au moins 1 h avant le départ.": "Drop it at the station at least 1 h before departure.",
  "Collez une étiquette sur chacun, puis déposez-les au point relais choisi.": "Stick a label on each one, then drop them at the pick-up point you chose.", "Collez une étiquette sur chacun, puis déposez-les en gare au moins 1 h avant le départ.": "Stick a label on each one, then drop them at the station at least 1 h before departure.",
};

// w : passe de l'anglais à une autre langue.
export function toEn(text: string, w: (en: string) => string = (s) => s): string {
  if (LABELS[text]) return w(LABELS[text]);
  for (const [re, en] of PATTERNS) {
    const m = re.exec(text);
    if (m) return w(en).replace(/\$(\d)/g, (_, n) => { const part = m[Number(n)], known = TAILS[part] ?? LABELS[part]; return known ? w(known) : part; });
  }
  return w(text); // même mot en français et en anglais
}
