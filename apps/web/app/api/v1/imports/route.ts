import { z } from "zod";
import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { parseJson } from "@web/lib/route-helpers";
import { rpcError, rpcJson, withPrincipal } from "@web/lib/route-execution";
const schema = z.object({
  importType: z.string().min(2).max(80),
  source: z.enum(["csv", "xlsx", "sftp", "api", "email"]),
  sourceFilePath: z.string().min(3).max(1000),
});
export async function GET(request: Request) {
  return withPrincipal(request, async (p, c) => {
    const limit = Math.min(
      Number(new URL(request.url).searchParams.get("limit") ?? 50),
      100,
    );
    const { data, error } = await apiRpc(p.client, "list_import_jobs", {
      ...principalArgs(p),
      p_limit: limit,
    });
    return error ? rpcError(error, c, "import_list_failed") : rpcJson(data, c);
  });
}
export async function POST(request: Request) {
  return withPrincipal(request, async (p, c) => {
    if (!c.idempotencyKey)
      return rpcJson(
        {
          error: { code: "idempotency_key_required", request_id: c.requestId },
        },
        c,
        400,
      );
    const body = await parseJson(request, schema, c);
    if (body instanceof Response) return body;
    const { data, error } = await apiRpc(p.client, "create_import_job", {
      ...principalArgs(p),
      p_import_type: body.importType,
      p_source: body.source,
      p_source_file_path: body.sourceFilePath,
      p_idempotency_key: c.idempotencyKey,
    });
    return error
      ? rpcError(error, c, "import_create_failed")
      : rpcJson(data, c, 202);
  });
}
