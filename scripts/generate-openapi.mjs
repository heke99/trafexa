import { readdirSync, readFileSync, writeFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import YAML from "yaml";
const root = "apps/web/app/api/v1";
const methods = ["GET", "POST", "PATCH", "PUT", "DELETE"];
function walk(dir) {
  return readdirSync(dir).flatMap((name) => {
    const p = join(dir, name);
    return statSync(p).isDirectory() ? walk(p) : name === "route.ts" ? [p] : [];
  });
}
function apiPath(file) {
  const rel = relative(root, file)
    .replace(/\\/g, "/")
    .replace(/\/route\.ts$/, "");
  return (
    "/" +
    rel
      .split("/")
      .map((s) =>
        s.startsWith("[") && s.endsWith("]") ? `{${s.slice(1, -1)}}` : s,
      )
      .join("/")
  );
}
function tag(path) {
  const first = path.split("/").filter(Boolean)[0] ?? "system";
  return first
    .split("-")
    .map((s) => s[0]?.toUpperCase() + s.slice(1))
    .join(" ");
}
function operation(method, path) {
  return (
    method.toLowerCase() +
    path
      .split("/")
      .filter(Boolean)
      .map((s) =>
        s.startsWith("{")
          ? "By" + s.slice(1, -1)[0].toUpperCase() + s.slice(2, -1)
          : s
              .split("-")
              .map((x) => x[0]?.toUpperCase() + x.slice(1))
              .join(""),
      )
      .join("")
  );
}
const paths = {};
for (const file of walk(root).sort()) {
  const source = readFileSync(file, "utf8");
  const p = apiPath(file);
  paths[p] = {};
  for (const method of methods) {
    if (
      !new RegExp(
        `export\\s+(?:async\\s+)?function\\s+${method}\\b|export\\s+const\\s+${method}\\b`,
      ).test(source)
    )
      continue;
    const params = [];
    for (const m of p.matchAll(/\{([^}]+)\}/g))
      params.push({
        name: m[1],
        in: "path",
        required: true,
        schema: { type: "string", format: "uuid" },
      });
    if (!["/health", "/me/workspaces", "/onboarding"].includes(p))
      params.push({ $ref: "#/components/parameters/OrganizationId" });
    params.push(
      { $ref: "#/components/parameters/RequestId" },
      { $ref: "#/components/parameters/CorrelationId" },
    );
    if (["POST", "PATCH", "PUT", "DELETE"].includes(method))
      params.push({ $ref: "#/components/parameters/IdempotencyKey" });
    const op = {
      tags: [tag(p)],
      operationId: operation(method, p),
      parameters: params,
      responses: {
        200: { $ref: "#/components/responses/Success" },
        400: { $ref: "#/components/responses/Error" },
        401: { $ref: "#/components/responses/Error" },
        403: { $ref: "#/components/responses/Error" },
        409: { $ref: "#/components/responses/Error" },
        429: { $ref: "#/components/responses/Error" },
        500: { $ref: "#/components/responses/Error" },
      },
    };
    if (["POST", "PATCH", "PUT"].includes(method))
      op.requestBody = {
        required: true,
        content: {
          "application/json": {
            schema: { type: "object", additionalProperties: true },
          },
        },
      };
    if (p === "/health") op.security = [];
    if (p === "/webhooks") op.deprecated = true;
    paths[p][method.toLowerCase()] = op;
  }
}
const doc = {
  openapi: "3.1.0",
  info: {
    title: "Trafexa API",
    version: "1.2.0",
    description:
      "Versioned API for transport orchestration. All business errors use stable language-neutral codes.",
  },
  servers: [
    { url: "https://api.trafexa.com/api/v1", description: "Production" },
    { url: "https://staging.api.trafexa.com/api/v1", description: "Staging" },
  ],
  security: [{ bearerAuth: [] }, { apiKeyAuth: [] }],
  paths,
  components: {
    securitySchemes: {
      bearerAuth: { type: "http", scheme: "bearer", bearerFormat: "JWT" },
      apiKeyAuth: { type: "apiKey", in: "header", name: "X-API-Key" },
    },
    parameters: {
      OrganizationId: {
        name: "X-Organization-Id",
        in: "header",
        required: true,
        schema: { type: "string", format: "uuid" },
      },
      RequestId: {
        name: "X-Request-Id",
        in: "header",
        required: false,
        schema: { type: "string", maxLength: 128 },
      },
      CorrelationId: {
        name: "X-Correlation-Id",
        in: "header",
        required: false,
        schema: { type: "string", maxLength: 128 },
      },
      IdempotencyKey: {
        name: "Idempotency-Key",
        in: "header",
        required: false,
        schema: { type: "string", minLength: 8, maxLength: 200 },
      },
    },
    schemas: {
      ErrorCode: {
        type: "string",
        enum: [
          "authentication_required",
          "email_not_verified",
          "workspace_required",
          "tenant_suspended",
          "tenant_blocked",
          "permission_denied",
          "scope_denied",
          "validation_failed",
          "version_conflict",
          "idempotency_payload_mismatch",
          "invalid_transition",
          "assignment_already_taken",
          "offer_not_active",
          "offer_expired",
          "resource_no_longer_qualified",
          "document_scan_pending",
          "document_quarantined",
          "pod_requirements_not_met",
          "assignment_not_completable",
          "financial_calculation_blocked",
          "dependency_unavailable",
          "rate_limit_exceeded",
          "not_found",
          "internal_error",
        ],
      },
      Error: {
        type: "object",
        required: ["error"],
        properties: {
          error: {
            type: "object",
            required: ["code", "message", "request_id"],
            properties: {
              code: { $ref: "#/components/schemas/ErrorCode" },
              message: { type: "string" },
              request_id: { type: "string" },
              details: { type: "object", additionalProperties: true },
            },
          },
        },
      },
      Success: { type: "object", additionalProperties: true },
    },
    responses: {
      Success: {
        description: "Successful response",
        content: {
          "application/json": {
            schema: { $ref: "#/components/schemas/Success" },
          },
        },
      },
      Error: {
        description: "Stable error response",
        content: {
          "application/json": {
            schema: { $ref: "#/components/schemas/Error" },
          },
        },
      },
    },
  },
};
writeFileSync("docs/06-openapi.yaml", YAML.stringify(doc, { lineWidth: 120 }));
console.log(`OpenAPI generated: ${Object.keys(paths).length} paths.`);
