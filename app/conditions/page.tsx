import type { Metadata } from "next";
import Link from "next/link";
import LegalPage, { LegalSection, Todo } from "@/components/Legal";

export const metadata: Metadata = { title: "Conditions d'utilisation — Transvia Africa", robots: { index: false } };

const CANCEL: [string, string][] = [
  ["Covoiturage et autocar", "Remboursement total à 24 h ou plus du départ, 50 % entre 6 h et 24 h, aucun remboursement ensuite. Si le conducteur ou la compagnie annule : remboursement total."],
  ["VTC", "Gratuit tant qu'aucun chauffeur n'a accepté, puis 500 FCFA de frais, et 1 000 FCFA une fois le chauffeur arrivé."],
  ["Colis", "Remboursement total tant que le colis n'est pas déposé en gare. Ensuite, l'annulation n'est plus possible."],
  ["Fret", "Remboursement total avant l'accord d'un chauffeur, puis 10 % de frais. Impossible une fois la marchandise en route."],
  ["Location", "Remboursement total jusqu'à 24 h avant le premier jour, puis 50 % du prix de la location. La caution est toujours rendue si le véhicule n'a pas été remis."],
  ["Transports publics", "Un ticket est remboursable tant qu'il n'a pas servi, un pass avant son premier jour."],
];

export default function ConditionsPage() {
  return (
    <LegalPage title="Conditions d'utilisation">
      <LegalSection title="1. Le service">
        <p>Transvia Africa met en relation des voyageurs, des expéditeurs et des locataires avec des conducteurs, des transporteurs, des loueurs et des opérateurs. Ces professionnels et particuliers réalisent eux-mêmes le transport ou la location. <Todo>statut et responsabilité de Transvia à préciser par le juriste</Todo></p>
      </LegalSection>
      <LegalSection title="2. Votre compte">
        <ul>
          <li>Un seul compte par personne, avec des informations exactes. <Todo>âge minimum</Todo></li>
          <li>Vous gardez votre mot de passe secret et vous êtes responsable de l&apos;usage de votre compte.</li>
          <li>Pour conduire, transporter, louer un véhicule ou exploiter une ligne, il faut faire vérifier son identité et ses documents. Transvia peut refuser, suspendre ou retirer cette autorisation, en indiquant le motif.</li>
          <li>Un document expiré ou refusé bloque les nouvelles activités jusqu&apos;à son renouvellement.</li>
        </ul>
      </LegalSection>
      <LegalSection title="3. Prix, paiement et Wallet">
        <ul>
          <li>Le prix total est affiché avant chaque paiement, en francs CFA. <Todo>taxes comprises ou non</Todo></li>
          <li>Le montant est débité du Wallet à la réservation, gardé en attente, puis versé au professionnel une fois le service rendu.</li>
          <li>Transvia retient une commission sur la part du professionnel : 8 % pour le covoiturage, l&apos;autocar, le VTC et le fret, 12 % pour les colis, 10 % pour la location, 5 % pour les transports publics.</li>
          <li>Pendant la version de test, les recharges du Wallet sont fictives : le solde n&apos;a aucune valeur et sera remis à zéro. <Todo>règles du Wallet réel : établissement qui garde les fonds, retraits, plafonds</Todo></li>
        </ul>
      </LegalSection>
      <LegalSection title="4. Annulation et remboursement">
        <dl className="space-y-2">{CANCEL.map(([k, v]) => <div key={k}><dt className="font-semibold">{k}</dt><dd>{v}</dd></div>)}</dl>
        <p>Les remboursements reviennent sur le Wallet.</p>
      </LegalSection>
      <LegalSection title="5. Règles de conduite">
        <ul>
          <li>Il est interdit de transporter ou d&apos;envoyer des produits illicites, dangereux ou inflammables.</li>
          <li>Les violences, menaces, discriminations, fraudes et faux documents entraînent la suspension du compte.</li>
          <li>Les codes de prise en charge, de retrait et de livraison ne se donnent qu&apos;au moment de la remise.</li>
        </ul>
      </LegalSection>
      <LegalSection title="6. Réclamations et litiges">
        <p>Signalez d&apos;abord le problème dans l&apos;espace concerné ou depuis la <Link href="/aide" className="font-semibold underline">page Aide</Link>. Pour les colis et les locations, l&apos;équipe Transvia examine le dossier et peut répartir les sommes gardées en attente. <Todo>délais de réponse, médiation et tribunal compétent</Todo></p>
      </LegalSection>
      <LegalSection title="7. Assurance">
        <p>Transvia ne vend aujourd&apos;hui aucune assurance de voyage ou de location. Pour les colis, le prix comprend une part appelée « assurance », selon la formule choisie : en cas de perte, de dommage ou de retard reconnu par l&apos;équipe, elle donne droit à une indemnité dans la limite de la valeur déclarée et du plafond de la formule. Aucun assureur n&apos;est encore partenaire. <Todo>nom de l&apos;assureur et contrat, ou autre nom pour cette garantie, à valider avant l&apos;ouverture</Todo></p>
      </LegalSection>
      <LegalSection title="8. Modification et droit applicable">
        <p>Si ces conditions changent, la nouvelle version sera affichée sur cette page. Le droit ivoirien s&apos;applique. <Todo>à confirmer par le juriste, notamment pour les autres pays</Todo></p>
      </LegalSection>
    </LegalPage>
  );
}
