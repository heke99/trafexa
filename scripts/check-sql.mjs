import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import pgQuery from "libpg-query";

const dirs = ["supabase/migrations", "supabase/tests"];
let count = 0;
for (const dir of dirs) {
  if (!existsSync(dir)) continue;
  for (const file of readdirSync(dir)
    .filter((f) => f.endsWith(".sql"))
    .sort()) {
    const sql = readFileSync(join(dir, file), "utf8").replace(/^\\.*$/gm, "");
    try {
      await pgQuery.parse(sql);
      count++;
    } catch (error) {
      console.error(`SQL syntax error in ${dir}/${file}:`, error.message);
      process.exit(1);
    }
  }
}
console.log(`SQL parser: ${count} filer godkända.`);
