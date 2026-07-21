const required = (name) => {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is required`);
  return value;
};
const base = required("TRAFEXA_TEST_API_BASE_URL");
const offerId = required("TRAFEXA_TEST_OFFER_ID");
const token = required("TRAFEXA_TEST_DRIVER_TOKEN");
const org = required("TRAFEXA_TEST_ORGANIZATION_ID");
const expected = Number(required("TRAFEXA_TEST_EXPECTED_VERSION"));
const attempts = Array.from({ length: 100 }, (_, i) =>
  fetch(`${base}/offers/${offerId}/accept`, {
    method: "POST",
    headers: {
      authorization: `Bearer ${token}`,
      "x-organization-id": org,
      "content-type": "application/json",
      "idempotency-key": `concurrency-${offerId}-${i}`,
    },
    body: JSON.stringify({
      expectedVersion: expected,
      deviceRequestId: `load-${crypto.randomUUID()}`,
    }),
  }).then(async (r) => ({
    status: r.status,
    body: await r.json().catch(() => null),
  })),
);
const results = await Promise.all(attempts);
const winners = results.filter((r) => r.body?.accepted === true);
const stableLosers = results.filter(
  (r) =>
    r.body?.reason === "assignment_already_taken" ||
    r.body?.error?.code === "conflict",
);
if (winners.length !== 1)
  throw new Error(`Expected exactly one winner, received ${winners.length}`);
if (stableLosers.length < 99)
  throw new Error(
    `Expected stable loser results, received ${stableLosers.length}`,
  );
console.log(
  JSON.stringify({
    attempts: results.length,
    winners: winners.length,
    stable_losers: stableLosers.length,
  }),
);
