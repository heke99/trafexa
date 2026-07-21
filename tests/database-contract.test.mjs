import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

const migrationsDirectory = new URL("../supabase/migrations/", import.meta.url);
const migrations = readdirSync(migrationsDirectory).sort();
const sql = migrations
  .map((file) => readFileSync(join(migrationsDirectory.pathname, file), "utf8"))
  .join("\n");

test("migration order is deterministic and timestamped", () => {
  assert.ok(migrations.length >= 9);
  assert.deepEqual(migrations, [...migrations].sort());
  for (const name of migrations) assert.match(name, /^\d{14}_[a-z0-9_]+\.sql$/);
});

test("acceptance RPC contains all concurrency barriers", () => {
  assert.match(sql, /create or replace function dispatch\.accept_offer/i);
  assert.match(sql, /for update/i);
  assert.match(sql, /assignments_one_active_per_transport_uidx/i);
  assert.match(sql, /where status = 'active'/i);
  assert.match(sql, /assignment_already_taken/i);
  assert.match(sql, /p_device_request_id/i);
  assert.match(sql, /integration\.idempotency_records/i);
  assert.match(sql, /resource_no_longer_qualified/i);
  assert.match(sql, /'dispatching','assigned'/i);
  assert.match(sql, /'assigned','accepted'/i);
});

test("transport mutations create event and audit records", () => {
  assert.match(sql, /app\.transport_status_events/i);
  assert.match(sql, /integration\.append_domain_event/i);
  assert.match(sql, /audit\.write_log/i);
  assert.match(sql, /audit_log_is_immutable/i);
});

test("money and version locking exist", () => {
  assert.match(sql, /amount_minor bigint/i);
  assert.match(sql, /currency_code text/i);
  assert.match(sql, /rate_versions/i);
  assert.match(sql, /workflow_version_id/i);
  assert.match(sql, /dispatch_policy_version_id/i);
});

test("offline assignment events are RPC-only and state-machine validated", () => {
  assert.match(
    sql,
    /create or replace function dispatch\.submit_assignment_event/i,
  );
  assert.match(sql, /sequence_out_of_order/i);
  assert.match(sql, /proof_of_delivery_required/i);
  assert.match(sql, /invalid_status_transition/i);
  assert.match(
    sql,
    /revoke insert on tracking\.tracking_events from authenticated/i,
  );
});
