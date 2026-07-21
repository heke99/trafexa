import { z } from "zod";
import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { parseJson } from "@web/lib/route-helpers";
import { rpcError, rpcJson, withPrincipal } from "@web/lib/route-execution";
const schema = z.object({
  provider: z.enum(["google", "here", "mapbox", "mock"]).default("google"),
});
export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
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
    const { id } = await params;
    const { data, error } = await apiRpc(
      p.client,
      "request_route_calculation",
      {
        ...principalArgs(p),
        p_transport_order_id: id,
        p_provider: body.provider,
        p_idempotency_key: c.idempotencyKey,
      },
    );
    return error
      ? rpcError(error, c, "route_calculation_failed")
      : rpcJson(data, c, 202);
  });
}
