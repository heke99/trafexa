import { apiRpc } from "@web/lib/api-rpc";
import { rpcError, rpcJson, withPrincipal } from "@web/lib/route-execution";
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (p, c) => {
      if (!p.actorUserId)
        return rpcJson(
          {
            error: {
              code: "user_authentication_required",
              request_id: c.requestId,
            },
          },
          c,
          403,
        );
      const { data, error } = await apiRpc(p.client, "activate_organization", {
        p_organization_id: p.organizationId,
        p_actor_user_id: p.actorUserId,
      });
      return error ? rpcError(error, c, "activation_failed") : rpcJson(data, c);
    },
    true,
  );
}
