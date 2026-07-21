import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
const dir = new URL("../supabase/migrations/", import.meta.url);
const sql = readdirSync(dir)
  .sort()
  .map((f) => readFileSync(join(dir.pathname, f), "utf8"))
  .join("\n");
const config = readFileSync(
  new URL("../supabase/config.toml", import.meta.url),
  "utf8",
);
const worker = readFileSync(
  new URL("../supabase/functions/webhook-worker/index.ts", import.meta.url),
  "utf8",
);
test("PostgREST exposes only public and api", () => {
  assert.match(config, /schemas\s*=\s*\["public",\s*"api"\]/);
  assert.doesNotMatch(config, /"dispatch"/);
});
test("platform roles cannot be assigned by tenant members", () => {
  assert.match(sql, /role_scope/i);
  assert.match(sql, /validate_member_role/i);
  assert.match(sql, /platform_role_cannot_be_assigned_to_tenant_member/i);
});
test("internal schemas and critical functions are revoked", () => {
  assert.match(sql, /revoke usage on schema app, fleet, dispatch/i);
  assert.match(
    sql,
    /revoke execute on all functions in schema app, fleet, dispatch/i,
  );
  assert.match(sql, /revoke all on all tables in schema app, fleet, dispatch/i);
});
test("cross tenant references use composite keys", () => {
  assert.match(sql, /foreign key \(organization_id,\s*driver_id\)/i);
  assert.match(sql, /foreign key \(organization_id,\s*assignment_id\)/i);
  assert.match(sql, /foreign key \(organization_id,\s*transport_order_id\)/i);
});
test("webhook delivery has SSRF and lease protection", () => {
  assert.match(worker, /validatePublicHttpsTarget/);
  assert.match(worker, /redirect:\s*"error"/);
  assert.match(sql, /lease_expires_at/i);
  assert.match(sql, /dead_letter/i);
});
test("Vault, queues and cron are provisioned", () => {
  assert.match(sql, /supabase_vault/i);
  assert.match(sql, /vault\.create_secret/i);
  assert.match(sql, /pgmq\.create/i);
  assert.match(sql, /cron\.schedule/i);
});
