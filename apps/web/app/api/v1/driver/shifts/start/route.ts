import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const { data, error } = await apiRpc(
        principal.client,
        "start_driver_shift",
        {
          p_organization_id: principal.organizationId,
          p_actor_user_id: principal.actorUserId,
        },
      );
      return error
        ? rpcError(error, context, "driver_shift_start_failed")
        : rpcJson(data, context);
    },
    true,
  );
}
