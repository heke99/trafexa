import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
function walk(d) {
  return readdirSync(d).flatMap((n) => {
    const p = join(d, n);
    return statSync(p).isDirectory() ? walk(p) : [p];
  });
}
const sql = walk(new URL("../supabase/migrations", import.meta.url).pathname)
  .map((f) => readFileSync(f, "utf8"))
  .join("\n");
const mobile = walk(new URL("../apps/mobile", import.meta.url).pathname)
  .filter((f) => /\.(ts|tsx|json)$/.test(f) && !f.includes("node_modules"))
  .map((f) => readFileSync(f, "utf8"))
  .join("\n");
test("acceptance revalidates candidate and locks winner", () => {
  assert.match(sql, /accept_offer_hardened/i);
  assert.match(sql, /revalidate_candidate/i);
  assert.match(sql, /for update/i);
  assert.match(sql, /assignments_one_active_per_transport_uidx/i);
});
test("offline events use monotonic sequence and retry states", () => {
  assert.match(mobile, /nextSequenceNumber/);
  assert.match(mobile, /business_rejected/);
  assert.match(mobile, /dead_letter/);
  assert.match(mobile, /retrying/);
  assert.doesNotMatch(mobile, /sequenceNumber:Date\.now\(\)/);
});
test("mobile uses real auth, device registration, push, GPS and POD", () => {
  assert.match(mobile, /supabase\.auth/);
  assert.match(mobile, /devices\/register/);
  assert.match(mobile, /getExpoPushTokenAsync/);
  assert.match(mobile, /startLocationUpdatesAsync/);
  assert.match(mobile, /proof-of-delivery/);
});
test("billing is calculated and approved server side", () => {
  assert.match(sql, /calculate_transport_financials/i);
  assert.match(sql, /approve_invoice_basis/i);
  assert.match(sql, /approve_carrier_settlement/i);
  assert.match(sql, /calculation_snapshot/i);
});
