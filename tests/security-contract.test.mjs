import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const rls = readFileSync(new URL("../supabase/migrations/20260720000800_rls_storage_realtime.sql", import.meta.url), "utf8");
const assignmentSync = readFileSync(new URL("../supabase/migrations/20260720001000_assignment_event_sync.sql", import.meta.url), "utf8");
const foundation = readFileSync(new URL("../supabase/migrations/20260720000100_foundation.sql", import.meta.url), "utf8");
const web = [
  "../apps/web/lib/supabase.ts",
  "../apps/web/app/api/v1/transport-orders/route.ts",
  "../apps/web/app/api/v1/offers/[id]/accept/route.ts"
].map((path) => readFileSync(new URL(path, import.meta.url), "utf8")).join("\n");

test("all domain schemas are denied by default and RLS is forced", () => {
  assert.match(foundation, /revoke all on schema app, fleet, dispatch/i);
  assert.match(rls, /enable row level security/i);
  assert.match(rls, /force row level security/i);
  assert.match(rls, /app\.is_organization_member/i);
  assert.match(rls, /app\.has_permission/i);
});

test("driver visibility is tied to own user id", () => {
  assert.match(rls, /d\.user_id=auth\.uid\(\)/i);
  assert.match(rls, /offer_recipients_read/i);
  assert.match(rls, /assignments_read/i);
});

test("storage uses private tenant path policies", () => {
  assert.match(rls, /storage_object_organization_id/i);
  assert.match(rls, /storage_tenant_read/i);
  assert.match(rls, /documents\.manage/i);
});

test("service role is only created server-side", () => {
  assert.match(web, /SUPABASE_SERVICE_ROLE_KEY/);
  assert.doesNotMatch(web, /NEXT_PUBLIC_SUPABASE_SERVICE_ROLE/);
});


test("mobile status events cannot bypass transactional RPC", () => {
  assert.match(assignmentSync, /drop policy if exists tracking_events_insert/i);
  assert.match(assignmentSync, /revoke insert on tracking\.tracking_events/i);
  assert.match(assignmentSync, /assignment_not_owned_by_driver/i);
});
