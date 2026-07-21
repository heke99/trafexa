import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function GET(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const { data, error } = await apiRpc(
      principal.client,
      "get_transport_timeline",
      { ...principalArgs(principal), p_transport_order_id: id },
    );
    return error
      ? rpcError(error, context, "transport_timeline_failed")
      : rpcJson(data, context);
  });
}
