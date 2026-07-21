import { z } from "zod";
import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { parseJson } from "@web/lib/route-helpers";
import { rpcError, rpcJson, withPrincipal } from "@web/lib/route-execution";
const schema = z.object({
  exportType: z.string().min(2).max(80),
  filters: z.record(z.string(), z.unknown()).default({}),
});
export async function GET(request: Request) {
  return withPrincipal(request, async (p, c) => {
    const limit = Math.min(
      Number(new URL(request.url).searchParams.get("limit") ?? 50),
      100,
    );
    const { data, error } = await apiRpc(p.client, "list_export_jobs", {
      ...principalArgs(p),
      p_limit: limit,
    });
    return error ? rpcError(error, c, "export_list_failed") : rpcJson(data, c);
  });
}
export async function POST(request: Request) {
  return withPrincipal(request, async (p, c) => {
    const body = await parseJson(request, schema, c);
    if (body instanceof Response) return body;
    const { data, error } = await apiRpc(p.client, "create_export_job", {
      ...principalArgs(p),
      p_export_type: body.exportType,
      p_filters: body.filters,
    });
    return error
      ? rpcError(error, c, "export_create_failed")
      : rpcJson(data, c, 202);
  });
}
