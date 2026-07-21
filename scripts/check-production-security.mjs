import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
const failures = [];
const read = (p) => readFileSync(p, "utf8");
const config = read("supabase/config.toml");
if (!/schemas\s*=\s*\["public",\s*"api"\]/.test(config))
  failures.push("PostgREST schemas must be public/api only");
for (const f of [
  "README.md",
  ".env.example",
  ".vscode/tasks.json",
  "package.json",
]) {
  const s = read(f);
  if (/docker desktop|supabase start|127\.0\.0\.1:54321/i.test(s))
    failures.push(`${f} contains local Docker/Supabase dependency`);
}
const migration = read(
  "supabase/migrations/20260721000100_production_security_foundation.sql",
);
for (const token of [
  "validate_member_role",
  "revoke execute on all functions",
  "pgmq.create",
  "cron.schedule",
  "supabase_vault",
])
  if (!migration.includes(token))
    failures.push(`Security migration missing ${token}`);
const worker = read("supabase/functions/webhook-worker/index.ts");
for (const token of [
  "validatePublicHttpsTarget",
  'redirect: "error"',
  "claim_webhook_tasks",
  "complete_webhook_task",
])
  if (!worker.includes(token)) failures.push(`Webhook worker missing ${token}`);
function walk(d) {
  return readdirSync(d).flatMap((n) => {
    if (n === "node_modules" || n === ".next" || n === "dist" || n === ".expo")
      return [];
    const p = join(d, n);
    return statSync(p).isDirectory() ? walk(p) : [p];
  });
}
for (const f of walk("apps").filter((f) => /\.(ts|tsx)$/.test(f))) {
  const s = read(f);
  if (/00000000-0000-0000-0000-000000000/.test(s))
    failures.push(`Hardcoded UUID in ${f}`);
  if (/127\.0\.0\.1:54321|supabase start|docker desktop/i.test(s))
    failures.push(`Local Supabase/Docker dependency in ${f}`);
  if (
    /\.schema\(["'](?:app|fleet|dispatch|tracking|documents|billing|integration|audit|configuration)["']\)/.test(
      s,
    )
  )
    failures.push(`Client/internal schema access in ${f}`);
}
if (failures.length) {
  console.error(failures.join("\n"));
  process.exit(1);
}
console.log("Production security static checks passed.");
