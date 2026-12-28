// Métiers partenaires, dans l'ordre où on les présente. Les pièces à fournir viennent de la base (role_catalog).
type Two = [string, string];
export type Job = { role: string; service: string; space: string; text: Two; earn: Two; steps: Partial<Record<Step, Two>> };
export type Step = "identite" | "pieces" | "validation" | "espace" | "vehicule" | "controle" | "lancement" | "employeur";
export type StepRow = { step: Step; state: "fait" | "a_faire" | "attente" | "refuse" | "plus_tard"; note: string | null };

export const COMMON: Partial<Record<Step, Two>> = {
  identite: ["Prouver votre identité", "Prove your identity"], pieces: ["Ajouter vos pièces", "Add your documents"], validation: ["Demander la validation à Transvia", "Ask Transvia for approval"],
  controle: ["Faire approuver les papiers du véhicule", "Get the vehicle documents approved"],
};
const car: Two = ["Ajouter votre véhicule", "Add your vehicle"], truck: Two = ["Ajouter votre camion", "Add your truck"];
export const GROUPS: { title: Two; jobs: Job[] }[] = [
  { title: ["Transporter des voyageurs", "Carry passengers"], jobs: [
    { role: "compagnie", service: "autocar", space: "/autocar/compagnie", text: ["Vendez vos billets d'autocar en ligne et au guichet.", "Sell your coach tickets online and at the counter."], earn: ["Vous recevez 92 % de chaque billet, à l'arrivée.", "You receive 92% of each ticket, on arrival."],
      steps: { espace: ["Créer la fiche de votre compagnie", "Create your company profile"], vehicule: ["Ajouter un autocar", "Add a coach"], controle: ["Faire approuver les papiers de l'autocar", "Get the coach documents approved"], lancement: ["Publier votre premier départ", "Publish your first departure"] } },
    { role: "chauffeur_autocar", service: "autocar", space: "/autocar/chauffeur", text: ["Conduisez les autocars d'une compagnie inscrite sur Transvia.", "Drive coaches for a company registered on Transvia."], earn: ["Vous êtes payé par votre compagnie.", "You are paid by your company."],
      steps: { employeur: ["Donner votre e-mail Transvia à votre compagnie : elle vous ajoute à son équipe", "Give your Transvia e-mail to your company: they add you to their team"] } },
    { role: "chauffeur_vtc", service: "vtc", space: "/vtc/chauffeur", text: ["Prenez des courses à Abidjan, quand vous voulez.", "Take rides in Abidjan, whenever you want."], earn: ["Vous recevez 92 % de chaque course.", "You receive 92% of each ride."],
      steps: { vehicule: ["Ajouter votre voiture, ou accepter celle d'une flotte", "Add your car, or accept one from a fleet"], lancement: ["Passer en ligne pour recevoir des courses", "Go online to receive rides"] } },
    { role: "flotte_vtc", service: "vtc", space: "/vtc/flotte", text: ["Confiez vos voitures à des chauffeurs VTC et suivez les recettes.", "Hand your cars to city ride drivers and follow the income."], earn: ["Vous fixez la part de chaque chauffeur, après la commission de 8 %.", "You set each driver's share, after the 8% commission."],
      steps: { espace: ["Donner un nom à votre flotte", "Name your fleet"], vehicule: ["Ajouter une voiture", "Add a car"], lancement: ["Confier la voiture à un chauffeur", "Hand the car to a driver"] } },
    { role: "conducteur_covoiturage", service: "covoiturage", space: "/covoiturage/conducteur", text: ["Partagez vos trajets entre villes et vos frais de route.", "Share your trips between cities, and your travel costs."], earn: ["Vous recevez 92 % de chaque place, une fois le trajet fini.", "You receive 92% of each seat, once the trip is over."],
      steps: { vehicule: car, lancement: ["Publier votre premier trajet", "Publish your first trip"] } },
    { role: "operateur_tp", service: "transports", space: "/transports/operateur", text: ["Affichez vos lignes et vendez vos tickets.", "Show your lines and sell your tickets."], earn: ["Vous recevez 95 % de chaque ticket.", "You receive 95% of each ticket."],
      steps: { espace: ["Créer la fiche de votre réseau", "Create your network profile"], vehicule: ["Ajouter une ligne et ses horaires", "Add a line and its timetable"], controle: ["Faire valider la ligne par Transvia", "Get the line approved by Transvia"] } },
  ] },
  { title: ["Livrer et transporter des marchandises", "Deliver and carry goods"], jobs: [
    { role: "coursier", service: "colis", space: "/colis/coursier", text: ["Collectez et livrez des colis à moto ou en camionnette.", "Collect and deliver parcels by motorbike or van."], earn: ["Vous recevez 88 % du prix à domicile, moins 200 FCFA si un point relais intervient.", "You receive 88% of the home delivery price, less 200 FCFA if a relay point is involved."],
      steps: { espace: ["Indiquer votre ville et votre véhicule", "Give your city and vehicle"], lancement: ["Passer en ligne pour recevoir des missions", "Go online to receive jobs"] } },
    { role: "point_relais", service: "colis", space: "/colis/relais", text: ["Recevez et remettez des colis dans votre boutique.", "Receive and hand over parcels in your shop."], earn: ["Vous recevez 200 FCFA par colis.", "You receive 200 FCFA per parcel."],
      steps: { espace: ["Décrire votre boutique et ses horaires", "Describe your shop and its opening hours"], controle: ["Faire valider la boutique par Transvia", "Get the shop approved by Transvia"] } },
    { role: "chauffeur_fret", service: "fret", space: "/fret/chauffeur", text: ["Trouvez des chargements pour votre camion, à l'aller et au retour.", "Find loads for your truck, both ways."], earn: ["Vous recevez 92 % du prix, à la livraison.", "You receive 92% of the price, on delivery."],
      steps: { vehicule: truck, lancement: ["Prendre votre première mission ou envoyer une offre", "Take your first job or send an offer"] } },
    { role: "flotte_fret", service: "fret", space: "/fret/flotte", text: ["Gérez vos camions, vos chauffeurs et leurs missions.", "Manage your trucks, your drivers and their jobs."], earn: ["Votre entreprise reçoit 92 % du prix, à la livraison.", "Your company receives 92% of the price, on delivery."],
      steps: { espace: ["Donner le nom de votre entreprise", "Give your company name"], vehicule: ["Ajouter un camion", "Add a truck"], lancement: ["Ajouter un chauffeur, qui accepte", "Add a driver, who accepts"] } },
    { role: "chauffeur_fret_salarie", service: "fret", space: "/fret/chauffeur", text: ["Conduisez les camions d'une entreprise inscrite sur Transvia.", "Drive trucks for a company registered on Transvia."], earn: ["Vous êtes payé par votre entreprise.", "You are paid by your company."],
      steps: { employeur: ["Donner votre e-mail Transvia à votre entreprise, puis accepter son invitation", "Give your Transvia e-mail to your company, then accept their invitation"] } },
  ] },
  { title: ["Louer un véhicule", "Rent out a vehicle"], jobs: [
    { role: "loueur", service: "location", space: "/location/loueur", text: ["Louez votre voiture, utilitaire ou camion, avec ou sans chauffeur.", "Rent out your car, van or truck, with or without a driver."], earn: ["Vous recevez 90 % de chaque location. La caution reste bloquée jusqu'au retour.", "You receive 90% of each rental. The deposit is held until the return."],
      steps: { vehicule: ["Publier l'annonce de votre véhicule", "Publish your vehicle listing"], controle: ["Faire valider l'annonce et les papiers", "Get the listing and documents approved"] } },
  ] },
];
export const JOBS = GROUPS.flatMap((g) => g.jobs);
export const jobOf = (role: string) => JOBS.find((j) => j.role === role);
export const stepLabel = (job: Job, step: Step): Two => job.steps[step] ?? COMMON[step]!;
export const isDone = (steps: StepRow[]) => steps.every((s) => s.state === "fait");
// À qui le tour ? La première étape pas finie qui dépend de la personne passe avant l'attente.
export const nextStep = (steps: StepRow[]) => steps.find((s) => s.state === "a_faire" || s.state === "refuse") ?? steps.find((s) => s.state === "attente");
