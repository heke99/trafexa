import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import YAML from "yaml";
const root = "apps/web/app/api/v1";
const methods = ["GET", "POST", "PATCH", "PUT", "DELETE"];
function walk(d) {
  return readdirSync(d).flatMap((n) => {
    const p = join(d, n);
    return statSync(p).isDirectory() ? walk(p) : n === "route.ts" ? [p] : [];
  });
}
function pathOf(f) {
  return (
    "/" +
    relative(root, f)
      .replace(/\\/g, "/")
      .replace(/\/route\.ts$/, "")
      .split("/")
      .map((s) => (s.startsWith("[") ? `{${s.slice(1, -1)}}` : s))
      .join("/")
  );
}
const actual = new Set();
for (const f of walk(root)) {
  const s = readFileSync(f, "utf8");
  for (const m of methods)
    if (
      new RegExp(
        `export\\s+(?:async\\s+)?function\\s+${m}\\b|export\\s+const\\s+${m}\\b`,
      ).test(s)
    )
      actual.add(`${m} ${pathOf(f)}`);
}
const doc = YAML.parse(readFileSync("docs/06-openapi.yaml", "utf8"));
const spec = new Set();
for (const [p, item] of Object.entries(doc.paths ?? {}))
  for (const m of methods) if (item[m.toLowerCase()]) spec.add(`${m} ${p}`);
const missing = [...actual].filter((x) => !spec.has(x));
const stale = [...spec].filter((x) => !actual.has(x));
if (missing.length || stale.length) {
  console.error({ missing, stale });
  process.exit(1);
}
console.log(`Route parity: ${actual.size} operations.`);
