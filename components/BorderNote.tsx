import { getTr } from "@/lib/langue";

// Rappel pour un voyage qui passe une frontière.
export default function BorderNote({ ask = false }: { ask?: boolean }) {
  const { tr } = getTr();
  return (
    <section className="space-y-2 rounded-xl border-2 border-amber bg-white p-4 text-sm">
      <h2 className="text-base font-bold">{tr("Voyage international", "International trip")}</h2>
      <p>{tr("Chaque voyageur doit avoir une pièce acceptée à la frontière (passeport ou carte d'identité, selon le pays), au même nom que le billet. Le carnet de vaccination contre la fièvre jaune est souvent demandé.", "Each traveller needs a document accepted at the border (passport or ID card, depending on the country), in the same name as the ticket. A yellow fever vaccination certificate is often required.")}</p>
      <p>{tr("Les règles changent : vérifiez-les auprès de l'ambassade avant de payer. Un voyageur refusé à la frontière n'est pas remboursé.", "Rules change: check with the embassy before paying. A traveller refused at the border is not refunded.")}</p>
      {ask && <label className="flex items-start gap-2 font-semibold"><input type="checkbox" name="papers" value="oui" required className="mt-1" />{tr("Tous les voyageurs ont leurs papiers pour ce voyage", "All travellers have their documents for this trip")}</label>}
    </section>
  );
}
