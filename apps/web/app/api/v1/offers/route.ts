import { paginationSchema } from "@trafexa/api";
import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function GET(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      if (!principal.actorUserId)
        return rpcJson(
          {
            error: {
              code: "user_authentication_required",
              request_id: context.requestId,
            },
          },
          context,
          403,
        );
      const query = paginationSchema.safeParse(
        Object.fromEntries(new URL(request.url).searchParams),
      );
      if (!query.success)
        return rpcJson(
          {
            error: { code: "validation_failed", request_id: context.requestId },
          },
          context,
          422,
        );
      const { data, error } = await apiRpc(principal.client, "list_offers", {
        p_organization_id: principal.organizationId,
        p_actor_user_id: principal.actorUserId,
        p_limit: query.data.limit,
      });
      return error
        ? rpcError(error, context, "offer_list_failed")
        : rpcJson(data, context);
    },
    true,
  );
}
