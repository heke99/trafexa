import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const { data, error } = await apiRpc(
      principal.client,
      "replay_webhook_delivery",
      { ...principalArgs(principal), p_delivery_id: id },
    );
    return error
      ? rpcError(error, context, "webhook_replay_failed")
      : rpcJson(data, context, 202);
  });
}
