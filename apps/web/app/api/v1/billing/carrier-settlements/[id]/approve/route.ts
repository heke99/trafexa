import { apiRpc } from "@web/lib/api-rpc";
import { rpcError, rpcJson, withPrincipal } from "@web/lib/route-execution";
export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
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
      if (!c.idempotencyKey)
        return rpcJson(
          {
            error: {
              code: "idempotency_key_required",
              request_id: c.requestId,
            },
          },
          c,
          400,
        );
      const { id } = await params;
      const { data, error } = await apiRpc(
        p.client,
        "approve_carrier_settlement",
        {
          p_organization_id: p.organizationId,
          p_settlement_id: id,
          p_actor_user_id: p.actorUserId,
          p_idempotency_key: c.idempotencyKey,
        },
      );
      return error
        ? rpcError(error, c, "settlement_approval_failed")
        : rpcJson(data, c);
    },
    true,
  );
}
