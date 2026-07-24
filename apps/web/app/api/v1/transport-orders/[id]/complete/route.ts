import { transportTransitionSchema } from "@trafexa/api";
import { criticalApiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";

export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  return withPrincipal(request, async (principal, context) => {
    if (!context.idempotencyKey)
      return rpcJson({ error: { code: "idempotency_key_required", request_id: context.requestId } }, context, 400);
    const { id } = await params;
    const body = await parseJson(request, transportTransitionSchema, context);
    if (body instanceof Response) return body;
    const { data, error } = await criticalApiRpc(principal.client, "complete_transport_order_command", {
      ...principalArgs(principal),
      p_transport_order_id: id,
      p_expected_version: body.expectedVersion,
      p_idempotency_key: context.idempotencyKey,
      p_request_id: context.requestId,
      p_correlation_id: context.correlationId,
    });
    return error ? rpcError(error, context, "transport_complete_failed") : rpcJson(data, context, data?.changed ? 200 : 409);
  });
}
