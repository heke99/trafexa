import { incidentSchema } from "@trafexa/api";
import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";
export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(
    request,
    async (principal, context) => {
      if (!context.idempotencyKey)
        return rpcJson(
          {
            error: {
              code: "idempotency_key_required",
              request_id: context.requestId,
            },
          },
          context,
          400,
        );
      const { id } = await params;
      const body = await parseJson(request, incidentSchema, context);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        principal.client,
        "create_incident",
        {
          p_organization_id: principal.organizationId,
          p_assignment_id: id,
          p_payload: body,
          p_actor_user_id: principal.actorUserId,
          p_idempotency_key: context.idempotencyKey,
        },
      );
      return error
        ? rpcError(error, context, "incident_create_failed")
        : rpcJson(data, context, 201);
    },
    true,
  );
}
