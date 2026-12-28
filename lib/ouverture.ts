import { fmtDate } from "@/lib/roles";

export type LaunchState = {
  topup_fake: boolean; test_accounts: number; backup_at: string | null; tick_at: string | null; tick_errors: string[]; my_devices: number; admins: number;
  identities: number; roles: number; tickets: number; sos: number; incidents: number; closed: string[]; partners: Record<string, number>; marks: Record<string, { at: string; note: string }>;
};
export type Point = { key: string; title: string; ok: boolean; must: boolean; text: string; link?: [string, string]; manual?: boolean; note?: string };

const SERVICES: [string, string, string[]][] = [
  ["autocar", "Autocar", ["compagnie"]], ["colis", "Colis", ["compagnie"]], ["vtc", "VTC", ["chauffeur_vtc"]], ["covoiturage", "Covoiturage", ["conducteur_covoiturage"]],
  ["fret", "Fret", ["chauffeur_fret", "flotte_fret"]], ["location", "Location", ["loueur"]], ["transports", "Transports publics", ["operateur_tp"]],
];
// Ce que le site ne peut pas voir lui-même : le Fondateur le coche.
const MANUAL: [string, boolean, string, string][] = [
  ["emails", true, "E-mails au nom de Transvia", "Ouvrir un compte d'envoi (Brevo, Resend…). Aujourd'hui les e-mails partent de Supabase, en anglais et en très petit nombre : beaucoup d'inscrits ne recevraient rien."],
  ["sauvegarde_auto", true, "Sauvegardes automatiques", "Prendre l'offre payante de Supabase. L'offre gratuite n'en fait aucune."],
  ["cadre", true, "Autorisations de l'activité", "Société, données personnelles, Wallet, licences de transport : à voir avec un juriste."],
  ["textes", true, "Conditions, confidentialité et mentions légales", "Donner les informations de la société et faire valider les textes."],
  ["assurance", true, "Assurance", "Signer avec un assureur, ou changer le nom de la part « assurance » des colis."],
  ["telephones", true, "Essais sur de vrais téléphones", "Alerte reçue avec Transvia fermé, position en direct, photo d'un document, scan d'un QR code."],
  ["hebergement", true, "Offre Vercel pour un site commercial", "Vérifier que votre offre permet un usage commercial."],
  ["tarifs", true, "Tarifs et commissions", "Relire les prix, les frais d'annulation et les commissions, puis les confirmer."],
  ["domaine", false, "Nom de domaine", "Une adresse à vous, plus courte et plus rassurante que vercel.app."],
  ["traductions", false, "Relecture des traductions", "Par une personne qui parle chaque langue, surtout les prix, les annulations et le SOS."],
  ["carte", false, "Fournisseur de carte payant", "La carte gratuite peut être coupée si le site a beaucoup de visiteurs."],
  ["mots_de_passe", false, "Refus des mots de passe déjà volés", "Un réglage de Supabase, disponible avec l'offre payante."],
  ["restauration", false, "Essai de restauration", "Remettre une sauvegarde sur une base neuve, une fois, pour être sûr qu'elle marche."],
];

export function launchPoints(s: LaunchState, books: boolean | null, essai: boolean, now = Date.now()): Point[] {
  const age = (d: string | null) => (d ? (now - Date.parse(d)) / 864e5 : Infinity);
  const count = (roles: string[]) => roles.reduce((n, r) => n + (s.partners[r] ?? 0), 0);
  const open = SERVICES.filter(([k]) => !s.closed.includes(k)), empty = open.filter(([, , r]) => count(r) === 0);
  const waiting = ([[s.identities, "identité(s)"], [s.roles, "demande(s) de rôle"]] as [number, string][]).filter(([n]) => n > 0).map(([n, l]) => `${n} ${l}`).join(", ");
  const tick = s.tick_at && age(s.tick_at) < 20 / 1440;
  const auto: Point[] = [
    { key: "paiement", must: true, ok: !s.topup_fake, title: "Vrais paiements", text: s.topup_fake ? "Recharges et retraits passent par un faux opérateur : l'argent est fictif. Ouvrez un compte marchand Mobile Money, puis demandez à Claude de le brancher." : "Un vrai opérateur est branché.", link: ["/admin/paiements", "Voir les paiements"] },
    { key: "essais", must: true, ok: s.test_accounts === 0 && !essai, title: "Données d'essai effacées", text: s.test_accounts > 0 ? `${s.test_accounts} comptes d'essai sont en ligne. À faire en dernier : écrivez à Claude « efface les essais ».` : essai ? "Les comptes sont effacés, il reste à retirer le bandeau « Site en test » : demandez-le à Claude." : "Plus aucun compte d'essai." },
    { key: "partenaires", must: true, ok: open.length > 0 && empty.length === 0, title: "Un vrai partenaire par service ouvert", text: open.length === 0 ? "Tous les services sont suspendus." : empty.length ? `Sans vrai partenaire prêt : ${empty.map(([, l]) => l).join(", ")}. Invitez-en un, ou suspendez le service en attendant.` : `Prêts : ${open.map(([, l]) => l).join(", ")}.`, link: ["/admin/partenaires", "Inviter un partenaire"] },
    { key: "sauvegarde", must: true, ok: age(s.backup_at) < 7, title: "Sauvegarde de moins de 7 jours", text: s.backup_at ? `Dernière : ${fmtDate(s.backup_at)}.` : "Aucune sauvegarde n'a encore été faite. Déconnectez-vous, reconnectez-vous, puis faites-la dans les 10 minutes.", link: ["/admin/sauvegarde", "Faire une sauvegarde"] },
    { key: "comptes", must: true, ok: books === true, title: "Comptabilité juste", text: books === null ? "Contrôle impossible pour le moment." : books ? "Chaque franc est retrouvé." : "Un écart a été trouvé.", link: ["/admin/finance", "Voir la Finance"] },
    { key: "taches", must: true, ok: Boolean(tick) && s.tick_errors.length === 0, title: "Tâches automatiques", text: !s.tick_at ? "Pas encore de passage enregistré : attendez 5 minutes." : !tick ? `Arrêtées depuis le ${fmtDate(s.tick_at)}. Prévenez Claude.` : s.tick_errors.length ? `En panne : ${s.tick_errors.join(" ; ")}. Prévenez Claude.` : `Dernier passage : ${fmtDate(s.tick_at)}, sans erreur.` },
    { key: "urgences", must: true, ok: s.sos + s.incidents === 0, title: "SOS et signalements traités", text: s.sos + s.incidents ? `${s.sos} SOS et ${s.incidents} signalement(s) attendent.` : "Rien en attente.", link: ["/admin/securite", "Ouvrir la Sécurité"] },
    { key: "alertes", must: true, ok: s.my_devices > 0, title: "Vos alertes", text: s.my_devices ? `Activées sur ${s.my_devices} appareil(s).` : "Aucun de vos appareils ne reçoit les alertes : vous pourriez manquer un SOS.", link: ["/notifications", "Activer les alertes"] },
    { key: "dossiers", must: false, ok: !waiting, title: "Dossiers à valider", text: waiting ? `En attente : ${waiting}.` : "Rien en attente.", link: ["/admin", "Ouvrir les validations"] },
    { key: "messages", must: false, ok: s.tickets === 0, title: "Messages reçus", text: s.tickets ? `${s.tickets} message(s) sans réponse.` : "Tous ont une réponse.", link: ["/admin/messages", "Répondre"] },
    { key: "equipe", must: false, ok: s.admins > 0, title: "Une deuxième personne pour vous remplacer", text: s.admins ? `${s.admins} autre(s) personne(s) peuvent valider et répondre à un SOS.` : "Vous êtes seul : si vous êtes absent, personne ne répond.", link: ["/admin/fondateur", "Donner un accès"] },
  ];
  return [...auto, ...MANUAL.map(([key, must, title, text]) => ({ key, must, title, text: s.marks[key] ? `Coché par vous le ${fmtDate(s.marks[key].at)}.` : text, ok: Boolean(s.marks[key]), manual: true, note: s.marks[key]?.note }))];
}
