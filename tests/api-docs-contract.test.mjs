import test from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";

const openapi = readFileSync(
  new URL("../docs/06-openapi.yaml", import.meta.url),
  "utf8",
);
const requiredDocs = [
  "01-database-and-migrations.md",
  "02-rls-rbac-matrix.md",
  "03-transport-state-machine.md",
  "04-dispatch-state-machine.md",
  "05-workflow-engine.md",
  "06-openapi.yaml",
  "07-webhook-catalog.md",
  "08-mobile-offline-sync.md",
  "09-canonical-integration-model.md",
  "10-screen-navigation.md",
  "11-notification-matrix.md",
  "12-pricing-contract-model.md",
  "13-test-acceptance-matrix.md",
  "14-operations-disaster-recovery.md",
  "15-phased-backlog.md",
];

test("all mandatory implementation documents exist", () => {
  for (const filename of requiredDocs)
    assert.equal(
      existsSync(new URL(`../docs/${filename}`, import.meta.url)),
      true,
      filename,
    );
});

test("OpenAPI contains minimum critical API and standard headers", () => {
  for (const route of [
    "/transport-orders:",
    "/transport-orders/{id}/dispatch:",
    "/offers/{id}/accept:",
    "/assignments/{id}/status-events:",
    "/assignments/{id}/proof-of-delivery:",
    "/webhook-subscriptions:",
    "/webhook-deliveries/{id}/replay:",
  ])
    assert.match(openapi, new RegExp(route.replace(/[{}]/g, "\\$&")));
  assert.match(openapi, /Idempotency-Key/);
  assert.match(openapi, /X-Organization-Id/);
  assert.match(openapi, /assignment_already_taken/);
});
