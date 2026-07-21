import { readFileSync } from "node:fs";
import YAML from "yaml";
const doc = YAML.parse(readFileSync("docs/06-openapi.yaml", "utf8"));
const failures = [];
if (doc.openapi !== "3.1.0") failures.push("OpenAPI must be 3.1.0");
if (!doc.paths || Object.keys(doc.paths).length < 30)
  failures.push("Too few API paths");
const ids = new Set();
for (const [path, item] of Object.entries(doc.paths ?? {})) {
  for (const [method, op] of Object.entries(item)) {
    if (!["get", "post", "patch", "put", "delete"].includes(method)) continue;
    if (!op.operationId)
      failures.push(`${method.toUpperCase()} ${path} lacks operationId`);
    else if (ids.has(op.operationId))
      failures.push(`Duplicate operationId ${op.operationId}`);
    else ids.add(op.operationId);
    if (!op.responses?.["500"])
      failures.push(`${method.toUpperCase()} ${path} lacks 500 response`);
  }
}
if (
  !doc.components?.securitySchemes?.bearerAuth ||
  !doc.components?.securitySchemes?.apiKeyAuth
)
  failures.push("Auth schemes missing");
if (failures.length) {
  console.error(failures.join("\n"));
  process.exit(1);
}
console.log(
  `OpenAPI: ${Object.keys(doc.paths).length} paths, ${ids.size} operations.`,
);
