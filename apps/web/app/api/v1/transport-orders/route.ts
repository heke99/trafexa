import { createHash } from "node:crypto";
import { createTransportOrderSchema, paginationSchema } from "@trafexa/api";
import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";

export async function GET(request: Request) {
  return withPrincipal(request, async (principal, context) => {
    const url = new URL(request.url);
    const query = paginationSchema.safeParse(
      Object.fromEntries(url.searchParams),
    );
    if (!query.success)
      return rpcJson(
        { error: { code: "validation_failed", request_id: context.requestId } },
        context,
        422,
      );
    const { data, error } = await apiRpc(
      principal.client,
      "list_transport_orders",
      {
        ...principalArgs(principal),
        p_limit: query.data.limit,
        p_offset: query.data.offset,
        p_status: query.data.status ?? null,
      },
    );
    return error
      ? rpcError(error, context, "transport_list_failed")
      : rpcJson(data, context);
  });
}

export async function POST(request: Request) {
  return withPrincipal(request, async (principal, context) => {
    if (!context.idempotencyKey)
      return rpcJson(
        {
          error: {
            code: "idempotency_key_required",
            request_id: context.requestId,
          },
        },
        context,
        400,
      );
    const body = await parseJson(request, createTransportOrderSchema, context);
    if (body instanceof Response) return body;
    const payloadHash = createHash("sha256")
      .update(JSON.stringify(body))
      .digest("hex");
    const { data, error } = await apiRpc(
      principal.client,
      "create_transport_order_command",
      {
        ...principalArgs(principal),
        p_payload: body,
        p_idempotency_key: context.idempotencyKey,
        p_payload_hash: payloadHash,
        p_request_id: context.requestId,
        p_correlation_id: context.correlationId,
      },
    );
    return error
      ? rpcError(error, context, "transport_create_failed")
      : rpcJson(data, context, 201);
  });
}
