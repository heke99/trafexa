import { createHash } from "node:crypto";
import { startDispatchSchema } from "@trafexa/api";
import { criticalApiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";

function dispatchPayloadHash(input: {
  transportOrderId: string;
  expectedVersion: number;
  policyVersionId: string | null;
}): string {
  return createHash("sha256")
    .update(JSON.stringify(input))
    .digest("hex");
}

export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(request, async (principal, context) => {
    if (!context.idempotencyKey)
      return rpcJson(
        { error: { code: "idempotency_key_required", request_id: context.requestId } },
        context,
        400,
      );
    const { id } = await params;
    const body = await parseJson(request, startDispatchSchema, context);
    if (body instanceof Response) return body;
    const policyVersionId = body.policyVersionId ?? null;
    const { data, error } = await criticalApiRpc(
      principal.client,
      "start_dispatch_command",
      {
        ...principalArgs(principal),
        p_transport_order_id: id,
        p_policy_version_id: policyVersionId,
        p_expected_version: body.expectedVersion,
        p_idempotency_key: context.idempotencyKey,
        p_payload_hash: dispatchPayloadHash({
          transportOrderId: id,
          expectedVersion: body.expectedVersion,
          policyVersionId,
        }),
        p_request_id: context.requestId,
        p_correlation_id: context.correlationId,
      },
    );
    return error
      ? rpcError(error, context, "dispatch_start_failed")
      : rpcJson(data, context, data?.started ? 202 : 409);
  });
}
