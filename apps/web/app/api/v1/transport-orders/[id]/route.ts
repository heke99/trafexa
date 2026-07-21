import { patchTransportOrderSchema } from "@trafexa/api";
import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";

export async function GET(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const { data, error } = await apiRpc(
      principal.client,
      "get_transport_order",
      { ...principalArgs(principal), p_transport_order_id: id },
    );
    return error
      ? rpcError(error, context, "transport_get_failed")
      : rpcJson({ data }, context);
  });
}

export async function PATCH(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const body = await parseJson(request, patchTransportOrderSchema, context);
    if (body instanceof Response) return body;
    const { expectedVersion, ...changes } = body;
    const { data, error } = await apiRpc(
      principal.client,
      "patch_transport_order",
      {
        ...principalArgs(principal),
        p_transport_order_id: id,
        p_expected_version: expectedVersion,
        p_changes: changes,
        p_request_id: context.requestId,
        p_correlation_id: context.correlationId,
      },
    );
    return error
      ? rpcError(error, context, "transport_update_failed")
      : rpcJson(data, context);
  });
}
