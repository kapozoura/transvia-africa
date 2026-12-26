export const VEHICLE_DOCS = ["Carte grise", "Assurance", "Visite technique"];
export const ID_FRONT = "Pièce d'identité (recto)";
export const ID_BACK = "Pièce d'identité (verso)";
export type Doc = { id: string; owner_id?: string; subject: string; subject_ref: string; label: string; created_at: string };
export const DOC_COLUMNS = "id, owner_id, subject, subject_ref, label, created_at";
export const findDoc = (docs: Doc[], subject: string, ref: string, label: string) =>
  docs.find((d) => d.subject === subject && d.subject_ref === ref && d.label === label);
