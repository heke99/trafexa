import { acceptOfferSchema } from "@trafexa/api";
import { criticalApiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";

export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const { id } = await params;
      const body = await parseJson(request, acceptOfferSchema, context);
      if (body instanceof Response) return body;
      if (!principal.actorUserId)
        return rpcJson({ error: { code: "user_authentication_required" } }, context, 403);
      const { data, error } = await criticalApiRpc(
        principal.client,
        "accept_offer_command",
        {
          p_organization_id: principal.organizationId,
          p_offer_id: id,
          p_expected_version: body.expectedVersion,
          p_device_request_id: body.deviceRequestId,
          p_actor_user_id: principal.actorUserId,
          p_request_id: context.requestId,
          p_correlation_id: context.correlationId,
        },
      );
      return error
        ? rpcError(error, context, "offer_accept_failed")
        : rpcJson(data, context, data?.accepted ? 200 : 409);
    },
    true,
  );
}
