import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const { data, error } = await apiRpc(
      principal.client,
      "delete_webhook_subscription",
      { ...principalArgs(principal), p_subscription_id: id },
    );
    return error
      ? rpcError(error, context, "webhook_delete_failed")
      : rpcJson(data, context);
  });
}
