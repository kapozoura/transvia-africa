import DocumentUpload from "@/components/DocumentUpload";
import { VEHICLE_DOCS, findDoc, type Doc } from "@/lib/documents";

export default function VehicleDocuments({ vehicleId, docs }: { vehicleId: string; docs: Doc[] }) {
  const missing = VEHICLE_DOCS.filter((l) => !findDoc(docs, "vehicule", vehicleId, l)).length;
  return (
    <details open={missing > 0} className="rounded border px-3 py-1">
      <summary className="cursor-pointer text-sm font-semibold">Papiers du véhicule : {missing > 0 ? `${missing} à ajouter avant l'approbation` : "complets"}</summary>
      {VEHICLE_DOCS.map((l) => <DocumentUpload key={l} subject="vehicule" subjectRef={vehicleId} label={l} doc={findDoc(docs, "vehicule", vehicleId, l)} />)}
    </details>
  );
}
