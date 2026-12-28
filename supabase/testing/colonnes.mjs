// Compare chaque lecture directe d'une table dans le code avec les droits réels de la base. Une colonne non autorisée fait échouer toute la lecture, sans message à l'écran.
// Usage : node supabase/testing/colonnes.mjs droits.json   (droits.json : { "table": ["colonne", …] } lisible par « authenticated »)
import { readFileSync, readdirSync } from "fs";
const rights = JSON.parse(readFileSync(process.argv[2], "utf8"));
const files = ["app", "components", "lib"].flatMap((d) => readdirSync(d, { recursive: true }).map((f) => `${d}/${f}`)).filter((f) => /\.tsx?$/.test(f));
const text = Object.fromEntries(files.map((f) => [f, readFileSync(f, "utf8")]));
const consts = (name, own) => [own, ...Object.values(text)].map((t) => new RegExp(`const ${name}\\s*(?::[^=]+)?=\\s*"([^"]+)"`).exec(t)?.[1]).find(Boolean);
const bad = [], unknown = []; let n = 0;
// « a, b:c, autre(x, y) » : noms simples d'un côté, tables liées de l'autre.
function verify(table, list, where) {
  const allowed = rights[table];
  if (!allowed) return bad.push(`${where} : table ${table} illisible`);
  let depth = 0, cur = ""; const parts = [];
  for (const c of list + ",") { if (c === "(") depth++; if (c === ")") depth--; if (c === "," && !depth) { parts.push(cur.trim()); cur = ""; } else cur += c; }
  for (const p of parts.filter(Boolean)) {
    const rel = /^(?:\w+:)?(\w+)(?:!\w+)*\(([\s\S]*)\)$/.exec(p);
    if (rel) verify(rel[1], rel[2], where); else { n++; const col = p.replace(/^\w+:/, ""); if (col !== "*" && !allowed.includes(col)) bad.push(`${where} : ${table}.${col} non autorisée`); }
  }
}
for (const [f, t] of Object.entries(text)) for (const m of t.matchAll(/\.from\("(\w+)"\)\s*\.select\(\s*(?:"([^"]*)"|(\w+))/g)) {
  const list = m[2] ?? consts(m[3], t);
  if (list) verify(m[1], list, f); else unknown.push(`${f} : ${m[3]}`);
}
console.log(`${n} colonnes vérifiées`, unknown.length ? `; non lues : ${unknown.join(", ")}` : "");
if (bad.length) { console.error([...new Set(bad)].join("\n")); process.exit(1); }
