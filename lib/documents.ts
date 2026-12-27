export const VEHICLE_DOCS = ["Carte grise", "Assurance", "Visite technique"];
export const ID_FRONT = "Pièce d'identité (recto)";
export const ID_BACK = "Pièce d'identité (verso)";
export type Doc = { id: string; owner_id?: string; subject: string; subject_ref: string; label: string; created_at: string; expires_on: string | null; review: string; review_reason: string | null };
export const DOC_COLUMNS = "id, owner_id, subject, subject_ref, label, created_at, expires_on, review, review_reason";
export const findDoc = (docs: Doc[], subject: string, ref: string, label: string) =>
  docs.find((d) => d.subject === subject && d.subject_ref === ref && d.label === label);
// Même règle que doc_needs_expiry en base.
export const needsExpiry = (subject: string, label: string) =>
  subject !== "identite" && (/^(Assurance|Permis)/.test(label) || ["Visite technique", "Licence de transport", "Autorisation de l'autorité", "Certificat médical"].includes(label));
export const isBlocked = (doc: Doc, today: string) => doc.review === "refuse" || (doc.expires_on !== null && doc.expires_on < today);
