import DocumentUpload from "@/components/DocumentUpload";
import { VEHICLE_DOCS, findDoc, isBlocked, type Doc } from "@/lib/documents";
import { dayPlus } from "@/lib/roles";

export default function VehicleDocuments({ vehicleId, docs }: { vehicleId: string; docs: Doc[] }) {
  const missing = VEHICLE_DOCS.filter((l) => !findDoc(docs, "vehicule", vehicleId, l)).length;
  const blocked = docs.filter((d) => d.subject === "vehicule" && d.subject_ref === vehicleId && isBlocked(d, dayPlus(0))).length;
  return (
    <details open={missing > 0 || blocked > 0} className="rounded border px-3 py-1">
      <summary className="cursor-pointer text-sm font-semibold">Papiers du véhicule : {missing > 0 ? `${missing} à ajouter avant l'approbation` : blocked > 0 ? `${blocked} à renouveler, le véhicule est bloqué` : "complets"}</summary>
      {VEHICLE_DOCS.map((l) => <DocumentUpload key={l} subject="vehicule" subjectRef={vehicleId} label={l} doc={findDoc(docs, "vehicule", vehicleId, l)} />)}
    </details>
  );
}
