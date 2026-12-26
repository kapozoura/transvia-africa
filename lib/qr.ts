// Générateur de QR code (norme ISO 18004), sans dépendance : texte en octets, correction d'erreur M, versions 1 à 10.
// [mots de correction par bloc, blocs groupe 1, données par bloc 1, blocs groupe 2, données par bloc 2]
const BLOCKS = [[10, 1, 16, 0, 0], [16, 1, 28, 0, 0], [26, 1, 44, 0, 0], [18, 2, 32, 0, 0], [24, 2, 43, 0, 0], [16, 4, 27, 0, 0], [18, 4, 31, 0, 0], [22, 2, 38, 2, 39], [22, 3, 36, 2, 37], [26, 4, 43, 1, 44]];
const ALIGN = [[], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34], [6, 22, 38], [6, 24, 42], [6, 26, 46], [6, 28, 50]];

const EXP: number[] = [];
const LOG: number[] = [];
for (let i = 0, x = 1; i < 255; i++) { EXP[i] = x; LOG[x] = i; x = x << 1 ^ (x > 127 ? 0x11d : 0); }
const mul = (a: number, b: number) => (a && b ? EXP[(LOG[a] + LOG[b]) % 255] : 0);

function correction(data: number[], n: number): number[] {
  let gen = [1];
  for (let i = 0; i < n; i++) gen = [...gen, 0].map((c, j) => c ^ (j ? mul(gen[j - 1], EXP[i]) : 0));
  const rest = [...data, ...Array<number>(n).fill(0)];
  for (let i = 0; i < data.length; i++) { const f = rest[i]; if (f) gen.forEach((g, j) => { rest[i + j] ^= mul(g, f); }); }
  return rest.slice(data.length);
}
function bch(value: number, poly: number, bits: number): number {
  let r = value << bits;
  const top = 31 - Math.clz32(poly);
  for (let i = 31 - Math.clz32(r || 1); i >= top; i--) if (r >> i & 1) r ^= poly << (i - top);
  return value << bits | r;
}
const MASKS: ((r: number, c: number) => boolean)[] = [
  (r, c) => (r + c) % 2 === 0, (r) => r % 2 === 0, (_, c) => c % 3 === 0, (r, c) => (r + c) % 3 === 0,
  (r, c) => (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0, (r, c) => r * c % 2 + r * c % 3 === 0,
  (r, c) => (r * c % 2 + r * c % 3) % 2 === 0, (r, c) => ((r + c) % 2 + r * c % 3) % 2 === 0,
];
function penalty(m: boolean[][]): number {
  const n = m.length;
  let score = 0, dark = 0;
  for (const line of [...m, ...m.map((_, c) => m.map((row) => row[c]))]) {
    const s = line.map((x) => (x ? "1" : "0")).join("");
    for (const run of s.match(/0{5,}|1{5,}/g) ?? []) score += run.length - 2;
    for (let i = 0; i + 11 <= n; i++) if (["10111010000", "00001011101"].includes(s.slice(i, i + 11))) score += 40;
  }
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) {
    if (m[r][c]) dark++;
    if (r && c && m[r][c] === m[r - 1][c] && m[r][c] === m[r][c - 1] && m[r][c] === m[r - 1][c - 1]) score += 3;
  }
  return score + 10 * Math.floor(Math.abs(dark * 20 - n * n * 10) / (n * n));
}

export function qrMatrix(text: string): boolean[][] {
  const bytes = Array.from(new TextEncoder().encode(text));
  const version = BLOCKS.findIndex(([, a, x, b, y], i) => (i < 9 ? 12 : 20) + bytes.length * 8 <= (a * x + b * y) * 8) + 1;
  if (!version) throw new Error("Texte trop long pour un QR code");
  const [ecc, n1, d1, n2, d2] = BLOCKS[version - 1];
  const capacity = n1 * d1 + n2 * d2;
  const bin = (v: number, len: number) => v.toString(2).padStart(len, "0");
  let bits = "0100" + bin(bytes.length, version < 10 ? 8 : 16) + bytes.map((b) => bin(b, 8)).join("");
  bits += "0".repeat(Math.min(4, capacity * 8 - bits.length));
  bits += "0".repeat((8 - bits.length % 8) % 8);
  const words = (bits.match(/.{8}/g) ?? []).map((b) => parseInt(b, 2));
  for (let i = 0; words.length < capacity; i++) words.push(i % 2 ? 0x11 : 0xec);

  const blocks: number[][] = [];
  for (let i = 0, at = 0; i < n1 + n2; i++) { const len = i < n1 ? d1 : d2; blocks.push(words.slice(at, at + len)); at += len; }
  const checks = blocks.map((b) => correction(b, ecc));
  const out: number[] = [];
  for (let i = 0; i < Math.max(d1, d2); i++) for (const b of blocks) if (i < b.length) out.push(b[i]);
  for (let i = 0; i < ecc; i++) for (const c of checks) out.push(c[i]);
  const stream = out.map((w) => bin(w, 8)).join("");

  const n = version * 4 + 17;
  const grid: boolean[][] = Array.from({ length: n }, () => Array<boolean>(n).fill(false));
  const fixed: boolean[][] = Array.from({ length: n }, () => Array<boolean>(n).fill(false));
  const set = (r: number, c: number, v: boolean) => { if (r >= 0 && c >= 0 && r < n && c < n) { grid[r][c] = v; fixed[r][c] = true; } };
  for (let i = 0; i < n; i++) { set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0); }
  for (const [r0, c0] of [[3, 3], [3, n - 4], [n - 4, 3]]) for (let r = -4; r <= 4; r++) for (let c = -4; c <= 4; c++) { const d = Math.max(Math.abs(r), Math.abs(c)); set(r0 + r, c0 + c, d !== 2 && d !== 4); }
  const centers = ALIGN[version - 1];
  for (const r0 of centers) for (const c0 of centers) {
    if ((r0 === 6 && c0 === 6) || (r0 === 6 && c0 === n - 7) || (r0 === n - 7 && c0 === 6)) continue;
    for (let r = -2; r <= 2; r++) for (let c = -2; c <= 2; c++) set(r0 + r, c0 + c, Math.max(Math.abs(r), Math.abs(c)) !== 1);
  }
  const format = (m: boolean[][] | null, mask: number) => {
    const f = bch(mask, 0x537, 10) ^ 0x5412; // correction M = 00
    const put = (r: number, c: number, i: number) => { if (m) m[r][c] = Boolean(f >> i & 1); else set(r, c, false); };
    for (let i = 0; i < 15; i++) {
      if (i < 6) put(i, 8, i); else if (i < 8) put(i + 1, 8, i); else put(n - 15 + i, 8, i);
      if (i < 8) put(8, n - 1 - i, i); else if (i === 8) put(8, 7, i); else put(8, 14 - i, i);
    }
  };
  format(null, 0);
  set(n - 8, 8, true);
  if (version >= 7) { const v = bch(version, 0x1f25, 12); for (let i = 0; i < 18; i++) { const on = Boolean(v >> i & 1); set(Math.floor(i / 3), n - 11 + i % 3, on); set(n - 11 + i % 3, Math.floor(i / 3), on); } }
  let k = 0;
  for (let right = n - 1, up = true; right > 0; right -= 2, up = !up) {
    if (right === 6) right--;
    for (let i = 0; i < n; i++) for (const c of [right, right - 1]) { const r = up ? n - 1 - i : i; if (!fixed[r][c]) grid[r][c] = stream[k++] === "1"; }
  }
  const tries = MASKS.map((mask, i) => { const m = grid.map((row, r) => row.map((v, c) => (fixed[r][c] ? v : v !== mask(r, c)))); format(m, i); return m; });
  return tries.reduce((best, m) => (penalty(m) < penalty(best) ? m : best));
}
