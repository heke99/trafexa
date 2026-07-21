import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function GET(request: Request) {
  return withPrincipal(request, async (principal, context) => {
    const { data, error } = await apiRpc(principal.client, "list_fleet", {
      ...principalArgs(principal),
      p_resource_type: "carriers",
    });
    return error
      ? rpcError(error, context, "carriers_list_failed")
      : rpcJson(data, context);
  });
}
