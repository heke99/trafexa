import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const root = new URL("../", import.meta.url);
const read = (path) => readFile(new URL(path, root), "utf8");

function functionBody(sql, qualifiedName) {
  const escaped = qualifiedName.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const match = sql.match(
    new RegExp(
      `create\\s+or\\s+replace\\s+function\\s+${escaped}\\s*\\(([\\s\\S]*?)\\)\\s*returns[\\s\\S]*?as\\s+\\$\\$([\\s\\S]*?)\\$\\$;`,
      "i",
    ),
  );
  assert.ok(match, `Function ${qualifiedName} must exist`);
  return { args: match[1], body: match[2] };
}

test("safe redirects reject encoded and backslash open redirects", async () => {
  const { safeInternalPath } = await import("../apps/web/lib/safe-redirect.ts");
  assert.equal(safeInternalPath("/control-center", "/onboarding"), "/control-center");
  assert.equal(safeInternalPath("//evil.example", "/onboarding"), "/onboarding");
  assert.equal(safeInternalPath("/%2f%2fevil.example", "/onboarding"), "/onboarding");
  assert.equal(safeInternalPath("/\\evil.example", "/onboarding"), "/onboarding");
  assert.equal(safeInternalPath("https://evil.example", "/onboarding"), "/onboarding");
});

test("mobile API origin never duplicates api version prefix", async () => {
  const { joinApiPath } = await import("../packages/api/src/url.ts");
  assert.equal(
    joinApiPath("https://app.trafexa.se/api/v1", "/api/v1/driver/home"),
    "https://app.trafexa.se/api/v1/driver/home",
  );
  assert.equal(
    joinApiPath("https://app.trafexa.se/", "api/v1/driver/home"),
    "https://app.trafexa.se/api/v1/driver/home",
  );
});

test("critical facade signatures forward all canonical parameters", async () => {
  const sql = await read("supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql");
  const dispatch = functionBody(sql, "api.start_dispatch_command");
  for (const name of [
    "p_payload_hash",
    "p_actor_user_id",
    "p_api_credential_id",
    "p_request_id",
    "p_correlation_id",
  ]) {
    assert.match(dispatch.args, new RegExp(`\\b${name}\\b`));
    assert.match(dispatch.body, new RegExp(`\\b${name}\\b`));
  }

  const accept = functionBody(sql, "api.accept_offer_command");
  assert.match(accept.args, /p_request_id\s+text/);
  assert.match(accept.args, /p_correlation_id\s+text/);
  assert.match(accept.body, /dispatch\.accept_offer_hardened\([\s\S]*p_request_id\s*,\s*p_correlation_id/);

  const event = functionBody(sql, "api.submit_assignment_event_command");
  for (const name of [
    "p_device_id",
    "p_stop_id",
    "p_expected_assignment_version",
    "p_payload_schema_version",
    "p_request_id",
    "p_correlation_id",
  ]) assert.match(event.args, new RegExp(`\\b${name}\\b`));
  assert.doesNotMatch(event.args, /p_to_status|p_expected_transport_version/);
});

test("assignment route sends server-derived event contract only", async () => {
  const route = await read("apps/web/app/api/v1/assignments/[id]/status-events/route.ts");
  assert.match(route, /p_expected_assignment_version/);
  assert.match(route, /p_stop_id/);
  assert.match(route, /p_device_id/);
  assert.doesNotMatch(route, /p_to_status|expectedTransportVersion/);
});

test("dispatch candidates require active driver vehicle binding", async () => {
  const sql = await read("supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql");
  assert.match(sql, /create table if not exists fleet\.driver_vehicle_shifts/);
  const engine = functionBody(sql, "dispatch.start_dispatch_engine");
  assert.match(engine.body, /from fleet\.driver_vehicle_shifts b/);
  assert.match(engine.body, /da\.status='available'/);
  assert.doesNotMatch(engine.body, /from fleet\.drivers d\s+join fleet\.vehicles v/);
  assert.match(engine.body, /order by candidate_score desc,d\.id,v\.id/);
});

test("onboarding cannot be completed by arbitrary JSON", async () => {
  const page = await read("apps/web/app/onboarding/page.tsx");
  const sql = await read("supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql");
  assert.doesNotMatch(page, /Stegdata \(JSON\)|<textarea/);
  const save = functionBody(sql, "api.save_onboarding_step");
  assert.match(save.body, /published_workflow_required/);
  assert.match(save.body, /active_driver_vehicle_binding_required/);
  assert.match(save.body, /canonical_activation_test_required/);
});

test("POD waits for clean scan before assignment completion", async () => {
  const sql = await read("supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql");
  const pod = functionBody(sql, "api.submit_proof_of_delivery");
  assert.match(pod.body, /pending_scan/);
  assert.doesNotMatch(pod.body, /billing\.calculate_transport_financials/);
  const worker = functionBody(sql, "api.complete_document_task");
  assert.match(worker.body, /verification_status='verified'/);
  assert.match(worker.body, /dispatch\.complete_assignment_canonical/);
});

test("offer acceptance locks the active driver vehicle binding", async () => {
  const sql = await read("supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql");
  const accept = functionBody(sql, "api.accept_offer_command");
  assert.match(accept.body, /from fleet\.driver_vehicle_shifts/);
  assert.match(accept.body, /for update/);
  assert.match(accept.body, /driver_id=v_binding\.driver_id or vehicle_id=v_binding\.vehicle_id/);
  assert.match(accept.body, /trailer_id=v_binding\.trailer_id/);
  const guard = functionBody(sql, "dispatch.validate_active_assignment_resources");
  assert.match(guard.body, /for update/);
  assert.match(guard.body, /resource_already_assigned/);
});

test("assignment event sequences must be contiguous", async () => {
  const sql = await read("supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql");
  const event = functionBody(sql, "dispatch.submit_assignment_event_canonical");
  assert.match(event.body, /p_sequence_number<>coalesce\(\(/);
  assert.match(event.body, /\),0\)\+1/);
});

test("POD validates signature and evidence documents together", async () => {
  const sql = await read("supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql");
  const pod = functionBody(sql, "api.submit_proof_of_delivery");
  assert.match(pod.body, /signatureDocumentId/);
  assert.match(pod.body, /pod_document_required/);
  assert.match(pod.body, /scan_status in \('infected','quarantined'\)/);
});

test("transport completion queues billing instead of calculating inline", async () => {
  const sql = await read("supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql");
  const completion = functionBody(sql, "dispatch.complete_assignment_canonical");
  assert.match(completion.body, /pgmq\.send\([\s\S]*'billing_calculations'/);
  assert.doesNotMatch(completion.body, /billing\.calculate_transport_financials/);
});

test("GPS positions are persisted before delivery and retried in order", async () => {
  const tracking = await read("apps/mobile/src/lib/tracking.ts");
  assert.match(tracking, /POSITION_QUEUE/);
  assert.match(tracking, /enqueuePosition/);
  assert.match(tracking, /flushTrackingPositions/);
  assert.match(tracking, /break;/);
  assert.doesNotMatch(tracking, /background delivery is best effort/);
});
