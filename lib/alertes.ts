import { createCipheriv, createECDH, createHmac, createPrivateKey, randomBytes, sign } from "crypto";

// Alertes Web Push sans bibliothèque : chiffrement RFC 8291 (aes128gcm) et signature VAPID RFC 8292.
const b64 = (b: Buffer) => b.toString("base64url");
const un64 = (s: string) => Buffer.from(s, "base64url");
const hmac = (key: Buffer, ...data: Buffer[]) => { const h = createHmac("sha256", key); data.forEach((d) => h.update(d)); return h.digest(); };
const ONE = Buffer.from([1]);

export type Keys = { public: string; private: string };
// Seuls services d'alerte acceptés (même liste que dans la base).
export const PUSH_HOST = /^(fcm\.googleapis\.com|jmt17\.google\.com|updates\.push\.services\.mozilla\.com|[a-z0-9-]+\.push\.apple\.com|[a-z0-9-]+(\.[a-z0-9-]+)*\.notify\.windows\.com)$/;

export function newKeys(): Keys {
  const e = createECDH("prime256v1");
  e.generateKeys();
  return { public: b64(e.getPublicKey()), private: b64(Buffer.concat([Buffer.alloc(32), e.getPrivateKey()]).subarray(-32)) };
}

// salt et sender ne servent qu'aux tests : une vraie alerte en tire de nouveaux à chaque envoi.
export function encrypt(text: string, p256dh: string, auth: string, salt: Buffer = randomBytes(16), sender?: string): Buffer {
  const e = createECDH("prime256v1");
  if (sender) e.setPrivateKey(un64(sender)); else e.generateKeys();
  const theirs = un64(p256dh), ours = e.getPublicKey();
  const ikm = hmac(hmac(un64(auth), e.computeSecret(theirs)), Buffer.from("WebPush: info\0"), theirs, ours, ONE);
  const prk = hmac(salt, ikm);
  const cek = hmac(prk, Buffer.from("Content-Encoding: aes128gcm\0"), ONE).subarray(0, 16);
  const nonce = hmac(prk, Buffer.from("Content-Encoding: nonce\0"), ONE).subarray(0, 12);
  const c = createCipheriv("aes-128-gcm", cek, nonce);
  const size = Buffer.alloc(4);
  size.writeUInt32BE(4096);
  return Buffer.concat([salt, size, Buffer.from([ours.length]), ours, c.update(Buffer.concat([Buffer.from(text), Buffer.from([2])])), c.final(), c.getAuthTag()]);
}

export function vapid(origin: string, keys: Keys, now = Date.now()): string {
  const pub = un64(keys.public);
  const key = createPrivateKey({ format: "jwk", key: { kty: "EC", crv: "P-256", d: keys.private, x: b64(pub.subarray(1, 33)), y: b64(pub.subarray(33)) } });
  const part = (o: object) => b64(Buffer.from(JSON.stringify(o)));
  const head = `${part({ typ: "JWT", alg: "ES256" })}.${part({ aud: origin, exp: Math.floor(now / 1000) + 12 * 3600, sub: "https://transvia-africa.vercel.app/aide" })}`;
  return `vapid t=${head}.${b64(sign("sha256", Buffer.from(head), { key, dsaEncoding: "ieee-p1363" }))}, k=${keys.public}`;
}

// « fini » : reçue par le service ; « parti » : cet appareil n'existe plus ; « plus tard » : à réessayer.
export async function send(job: { endpoint: string; p256dh: string; auth: string; ttl: number }, text: string, keys: Keys): Promise<"fini" | "parti" | "plus tard"> {
  try {
    const url = new URL(job.endpoint);
    if (url.protocol !== "https:" || url.port || url.username || !PUSH_HOST.test(url.hostname)) return "parti";
    const res = await fetch(url, {
      method: "POST", redirect: "error", signal: AbortSignal.timeout(6000), cache: "no-store",
      headers: { Authorization: vapid(url.origin, keys), "Content-Encoding": "aes128gcm", "Content-Type": "application/octet-stream", TTL: String(job.ttl), Urgency: "high" },
      body: new Uint8Array(encrypt(text, job.p256dh, job.auth)),
    });
    if (res.ok) return "fini";
    if ([400, 401, 403].includes(res.status)) console.error("alerte refusée", url.hostname, res.status, (await res.text()).slice(0, 200));
    return [404, 410].includes(res.status) ? "parti" : "plus tard";
  } catch {
    return "plus tard";
  }
}
