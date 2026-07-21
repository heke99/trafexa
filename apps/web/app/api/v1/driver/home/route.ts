import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function GET(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const { data, error } = await apiRpc(
        principal.client,
        "get_driver_home",
        {
          p_organization_id: principal.organizationId,
          p_actor_user_id: principal.actorUserId,
        },
      );
      return error
        ? rpcError(error, context, "driver_home_failed")
        : rpcJson({ data }, context);
    },
    true,
  );
}
