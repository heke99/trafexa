import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";

const root = process.cwd();
const required = [
  "package-lock.json",
  ".env.example",
  "apps/web/package.json",
  "apps/mobile/package.json",
  "supabase/config.toml",
  "supabase/migrations/20260720000700_transactional_rpcs.sql",
  "docs/06-openapi.yaml",
];

const failures = [];
const nodeMajor = Number.parseInt(
  process.versions.node.split(".")[0] ?? "0",
  10,
);
if (nodeMajor < 22)
  failures.push(`Node.js 22+ krävs, hittade ${process.versions.node}.`);

for (const file of required) {
  if (!existsSync(resolve(root, file))) failures.push(`Saknad fil: ${file}`);
}

const envFile = resolve(root, ".env.local");
if (!existsSync(envFile)) {
  failures.push(
    ".env.local saknas. Kopiera .env.example och fyll i Supabase-värden.",
  );
} else {
  const env = readFileSync(envFile, "utf8");
  if (env.includes("replace-with-"))
    failures.push(".env.local innehåller fortfarande platshållarvärden.");
}

if (failures.length > 0) {
  console.error("Trafexa doctor hittade följande:\n- " + failures.join("\n- "));
  process.exitCode = 1;
} else {
  console.log("Trafexa doctor: grundmiljön ser korrekt ut.");
}
