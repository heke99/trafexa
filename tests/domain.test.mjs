import test from "node:test";
import assert from "node:assert/strict";
import {
  canTransition,
  isTerminalStatus,
} from "../packages/domain/src/status.ts";
import { matchResources } from "../packages/domain/src/matching.ts";

const resource = (overrides = {}) => ({
  resourceId: "resource-a",
  driverId: "driver-a",
  vehicleId: "vehicle-a",
  available: true,
  distanceMeters: 1000,
  etaSeconds: 300,
  priceMinor: 50000,
  punctualityRate: 0.98,
  acceptanceRate: 0.9,
  co2GramsPerKm: 80,
  vehicleType: "truck",
  capacityKg: 5000,
  capacityM3: 30,
  palletCapacity: 18,
  certificates: ["adr"],
  capabilities: ["tail_lift"],
  languages: ["sv", "en"],
  ...overrides,
});
const weights = {
  eta: 0.4,
  price: 0.25,
  punctuality: 0.2,
  acceptanceRate: 0.1,
  co2: 0.05,
};

test("transport state machine permits only declared transitions", () => {
  assert.equal(canTransition("draft", "confirmed"), true);
  assert.equal(canTransition("draft", "delivered"), false);
  assert.equal(canTransition("delivered", "completed"), true);
  assert.equal(isTerminalStatus("completed"), true);
  assert.equal(isTerminalStatus("accepted"), false);
});

test("hard requirements exclude before ranking", () => {
  const results = matchResources(
    [
      resource(),
      resource({
        resourceId: "resource-b",
        certificates: [],
        etaSeconds: 50,
        priceMinor: 100,
      }),
    ],
    { vehicleType: "truck", requiredCertificates: ["adr"] },
    weights,
  );
  assert.equal(results[0].resourceId, "resource-a");
  assert.equal(results[0].qualified, true);
  assert.equal(results[1].qualified, false);
  assert.deepEqual(results[1].exclusionReasons, ["missing_certificate:adr"]);
});

test("ranking is deterministic on equal scores", () => {
  const results = matchResources(
    [resource({ resourceId: "b" }), resource({ resourceId: "a" })],
    {},
    weights,
  );
  assert.deepEqual(
    results.map((item) => item.resourceId),
    ["a", "b"],
  );
});
