import { criticalApiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";

export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const { data, error } = await criticalApiRpc(principal.client, "validate_transport_order_command", {
      ...principalArgs(principal),
      p_transport_order_id: id,
    });
    return error ? rpcError(error, context, "transport_validate_failed") : rpcJson(data, context, data?.valid ? 200 : 422);
  });
}
