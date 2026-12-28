// Fichier de sauvegarde : « TVSAUV1\n », sel (16 octets), iv (12 octets), puis données compressées et chiffrées (AES-256-GCM, clé tirée du mot de passe par PBKDF2).
// Même code dans le navigateur et dans l'outil de restauration.
export type Backup = { format: string; made_at: string; skipped: string[]; tables: Record<string, Record<string, unknown>[]>; accounts: { id: string; email: string; created_at: string; meta: unknown }[]; files: { bucket: string; name: string }[] };
const MAGIC = new TextEncoder().encode("TVSAUV1\n");
const ROUNDS = 600000;

async function keyOf(password: string, salt: Uint8Array) {
  const raw = await crypto.subtle.importKey("raw", new TextEncoder().encode(password.normalize("NFC")), "PBKDF2", false, ["deriveKey"]);
  return crypto.subtle.deriveKey({ name: "PBKDF2", hash: "SHA-256", salt: salt as BufferSource, iterations: ROUNDS }, raw, { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
}
const through = async (data: BlobPart, how: CompressionStream | DecompressionStream) => new Response(new Blob([data]).stream().pipeThrough(how as unknown as ReadableWritablePair<Uint8Array, Uint8Array>)).arrayBuffer();

export async function seal(backup: Backup, password: string): Promise<Blob> {
  const salt = crypto.getRandomValues(new Uint8Array(16)), iv = crypto.getRandomValues(new Uint8Array(12));
  const small = await through(JSON.stringify(backup), new CompressionStream("gzip"));
  const hidden = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: MAGIC }, await keyOf(password, salt), small);
  return new Blob([MAGIC, salt, iv, hidden], { type: "application/octet-stream" });
}

export async function unseal(file: ArrayBuffer, password: string): Promise<Backup> {
  const all = new Uint8Array(file);
  if (all.length < 60 || MAGIC.some((b, i) => all[i] !== b)) throw new Error("Ce fichier n'est pas une sauvegarde Transvia");
  const salt = all.slice(8, 24), iv = all.slice(24, 36);
  let small: ArrayBuffer;
  try {
    small = await crypto.subtle.decrypt({ name: "AES-GCM", iv, additionalData: MAGIC }, await keyOf(password, salt), all.slice(36));
  } catch {
    throw new Error("Mot de passe faux, ou fichier abîmé");
  }
  const backup = JSON.parse(new TextDecoder().decode(await through(small, new DecompressionStream("gzip")))) as Backup;
  if (backup.format !== "transvia-1") throw new Error("Version de sauvegarde inconnue");
  return backup;
}
export const rowsOf = (b: Backup) => Object.values(b.tables).reduce((n, t) => n + t.length, 0);
