import type { Metadata } from "next";
import Link from "next/link";
import LegalPage, { LegalSection, Todo } from "@/components/Legal";

export const metadata: Metadata = { title: "Confidentialité — Transvia Africa", robots: { index: false } };

export default function ConfidentialitePage() {
  return (
    <LegalPage title="Politique de confidentialité">
      <p>Cette page explique quelles informations Transvia Africa utilise et pourquoi. En Côte d&apos;Ivoire, la protection des données personnelles relève de la loi n° 2013-450 du 19 juin 2013 et de l&apos;ARTCI. Déclaration auprès de l&apos;ARTCI : <Todo>numéro</Todo></p>
      <LegalSection title="Les informations que nous utilisons">
        <ul>
          <li><b>Votre compte</b> : nom, e-mail, téléphone, ville.</li>
          <li><b>Votre identité</b>, si vous louez un véhicule ou demandez un rôle : type, numéro et photo de la pièce.</li>
          <li><b>Vos documents professionnels</b> : permis, assurance, papiers du véhicule, licences.</li>
          <li><b>Vos opérations</b> : trajets, courses, colis, locations, titres, notes, réclamations et mouvements du Wallet.</li>
          <li><b>Les personnes que vous indiquez</b>, comme le nom et le téléphone du destinataire d&apos;un colis.</li>
          <li><b>Vos recherches suivies</b> avec « Prévenez-moi » : villes et dates, effacées quand vous les retirez, sinon 90 jours après leur création une fois terminées. L&apos;équipe en voit seulement le nombre par trajet, sans les noms.</li>
          <li><b>Les problèmes du site</b> : quand une page tombe en panne, le site note la page, le message technique, le type d&apos;appareil et le compte concerné. Si vous signalez un problème, votre message et votre capture d&apos;écran sont lus par l&apos;équipe.</li>
          <li><b>Vos recharges et retraits</b> : opérateur choisi, numéro Mobile Money, montant et résultat. La Finance de Transvia les voit pour contrôler les paiements. Transvia ne demande et ne garde jamais votre code secret Mobile Money.</li>
          <li><b>Vos démarches de partenaire</b> : le métier commencé et sa date. L&apos;équipe chargée des validations voit ce qui manque, votre nom, votre téléphone et votre e-mail, pour vous aider. Vous pouvez retirer une démarche tant qu&apos;elle n&apos;est pas validée.</li>
          <li><b>Vos messages et signalements</b> à l&apos;équipe Transvia.</li>
          <li><b>Vos contacts de confiance</b> : nom et téléphone, visibles par vous seul sur le site.</li>
        </ul>
        <p>Le site ne lit la position GPS de votre téléphone que si vous l&apos;autorisez, dans trois cas : vous lancez une alerte SOS (elle est effacée si vous annulez l&apos;alerte), vous touchez « Ma position » pour indiquer un lieu (course VTC, colis ou rendez-vous de covoiturage), ou, si vous êtes chauffeur VTC, chauffeur d&apos;autocar, coursier, conducteur de covoiturage ou chauffeur de fret, vous choisissez de montrer votre position pendant une mission. La voient alors : le client de la course VTC ; pour un colis, l&apos;expéditeur et le destinataire qui a son lien ; pour un autocar, les voyageurs montés à bord ; pour un covoiturage, les passagers confirmés ; pour le fret, les clients dont la marchandise est dans le camion ; et le proche à qui un voyageur à bord a envoyé son lien de partage. Seule la dernière position est gardée, puis effacée à la fin de la mission. Le site n&apos;affiche pas de publicité.</p>
        <p>Le lieu exact d&apos;une course VTC est montré au chauffeur qui l&apos;a acceptée, puis effacé quand la course se termine. Celui d&apos;un colis à domicile n&apos;est montré qu&apos;à l&apos;expéditeur et au coursier de la mission, même quand le destinataire l&apos;a indiqué lui-même avec son lien, et celui d&apos;un covoiturage qu&apos;aux passagers qui ont réservé ; ils sont effacés de la même façon. Le fond de carte vient d&apos;OpenStreetMap : quand vous ouvrez une carte, ce service reçoit l&apos;adresse internet de votre appareil et la zone affichée. Si le chauffeur ouvre Google Maps ou Waze, ce service reçoit le lieu.</p>
        <p>Si vous activez les alertes sur un appareil, Transvia garde l&apos;adresse d&apos;envoi fournie par le navigateur (service d&apos;alerte de Google, Apple, Mozilla ou Microsoft). Le texte des alertes est chiffré : ce service ne peut pas le lire. Cette adresse est effacée quand vous coupez les alertes ou vous déconnectez.</p>
      </LegalSection>
      <LegalSection title="Pourquoi">
        <p>Pour fournir le service demandé, vérifier les conducteurs et les loueurs, gérer les paiements et les litiges, prévenir la fraude et respecter la loi.</p>
      </LegalSection>
      <LegalSection title="Qui peut les voir">
        <ul>
          <li><b>L&apos;autre partie</b>, seulement ce qui est utile : par exemple, le loueur et le locataire voient leurs noms et téléphones une fois la demande acceptée, et le loueur voit le numéro de permis.</li>
          <li><b>Les membres autorisés de l&apos;équipe Transvia.</b> Vos pièces ne sont ouvertes que par les personnes chargées des validations, et chaque ouverture par l&apos;équipe est enregistrée.</li>
          <li><b>Nos hébergeurs</b> : Vercel pour le site, Supabase pour la base et les fichiers, conservés en Irlande. Ces données sortent donc de Côte d&apos;Ivoire. <Todo>autorisation de transfert à vérifier par le juriste</Todo></li>
          <li><b>Le proche à qui vous envoyez un lien de partage</b> : votre prénom, le trajet, son avancement, le prénom du chauffeur et le véhicule.</li>
          <li>Les autorités, quand la loi l&apos;exige.</li>
        </ul>
        <p>Nous ne vendons pas vos données.</p>
      </LegalSection>
      <LegalSection title="Combien de temps">
        <p><Todo>durées à fixer par type de donnée : compte, pièces d&apos;identité, opérations financières, messages</Todo></p>
      </LegalSection>
      <LegalSection title="Vos droits">
        <p>Vous pouvez demander à consulter, corriger ou supprimer vos données, ou vous opposer à leur usage. Le nom, le téléphone et la ville se corrigent directement dans <Link href="/compte" className="font-semibold underline">Mon compte</Link>. Pour le reste, <Link href="/aide" className="font-semibold underline">écrivez-nous depuis la page Aide</Link>. Certaines informations, comme les opérations financières, peuvent devoir être conservées. Vous pouvez aussi saisir l&apos;ARTCI.</p>
      </LegalSection>
      <LegalSection title="Cookies">
        <p>Le site utilise les cookies nécessaires pour vous garder connecté et retenir votre langue. Vos billets peuvent être gardés sur votre appareil pour être montrés sans réseau ; ils sont effacés à la déconnexion. Si vous ouvrez un lien de campagne Transvia ou le lien d&apos;invitation d&apos;un proche, un cookie retient ce lien pendant 7 jours : si vous créez un compte, nous savons quelle campagne ou quelle personne vous a fait venir. Si vous créez votre compte depuis la page d&apos;un métier partenaire, un cookie retient cette page pendant 7 jours pour vous y ramener.</p>
      </LegalSection>
    </LegalPage>
  );
}
