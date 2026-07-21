const required = (n) => {
  const v = process.env[n];
  if (!v) throw new Error(`${n} is required`);
  return v;
};
const base = required("TRAFEXA_TEST_API_BASE_URL");
const token = required("TRAFEXA_TEST_TENANT_A_TOKEN");
const orgB = required("TRAFEXA_TEST_TENANT_B_ID");
const resource = required("TRAFEXA_TEST_TENANT_B_TRANSPORT_ID");
const response = await fetch(`${base}/transport-orders/${resource}`, {
  headers: { authorization: `Bearer ${token}`, "x-organization-id": orgB },
});
if (![401, 403, 404].includes(response.status))
  throw new Error(`Cross-tenant request returned ${response.status}`);
console.log(
  JSON.stringify({ cross_tenant_status: response.status, blocked: true }),
);
