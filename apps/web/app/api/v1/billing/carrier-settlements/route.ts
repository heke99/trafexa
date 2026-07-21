import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { rpcError, rpcJson, withPrincipal } from "@web/lib/route-execution";
export async function GET(request: Request) {
  return withPrincipal(request, async (p, c) => {
    const limit = Math.min(
      Number(new URL(request.url).searchParams.get("limit") ?? 50),
      100,
    );
    const { data, error } = await apiRpc(p.client, "list_carrier_settlements", {
      ...principalArgs(p),
      p_limit: limit,
    });
    return error
      ? rpcError(error, c, "settlement_list_failed")
      : rpcJson(data, c);
  });
}
