import type { Metadata } from "next";
import Link from "next/link";
import LegalPage, { LegalSection, Todo } from "@/components/Legal";

export const metadata: Metadata = { title: "Mentions légales — Transvia Africa", robots: { index: false } };

export default function MentionsPage() {
  return (
    <LegalPage title="Mentions légales">
      <LegalSection title="Éditeur du site">
        <ul>
          <li>Dénomination sociale : <Todo>à compléter</Todo></li>
          <li>Forme et capital social : <Todo>à compléter</Todo></li>
          <li>Siège social : <Todo>adresse complète</Todo></li>
          <li>Registre du commerce (RCCM) : <Todo>numéro</Todo></li>
          <li>Numéro d&apos;identification fiscale : <Todo>numéro</Todo></li>
          <li>E-mail et téléphone : <Todo>à compléter</Todo></li>
          <li>Responsable de la publication : <Todo>nom</Todo></li>
        </ul>
      </LegalSection>
      <LegalSection title="Autorisations">
        <p>Autorisations ou agréments liés au transport et aux paiements : <Todo>références et autorité qui les a délivrés, si l&apos;activité y est soumise</Todo></p>
      </LegalSection>
      <LegalSection title="Hébergement">
        <ul>
          <li>Site : Vercel Inc. <Todo>adresse</Todo></li>
          <li>Base de données et fichiers : Supabase, centre de données situé en Irlande <Todo>adresse</Todo></li>
        </ul>
      </LegalSection>
      <p>Une question ? <Link href="/aide" className="font-semibold underline">Écrivez-nous depuis la page Aide</Link>.</p>
    </LegalPage>
  );
}
