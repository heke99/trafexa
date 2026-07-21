import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function GET(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const { data, error } = await apiRpc(principal.client, "get_assignment", {
      ...principalArgs(principal),
      p_assignment_id: id,
    });
    return error
      ? rpcError(error, context, "assignment_get_failed")
      : rpcJson(data, context);
  });
}
