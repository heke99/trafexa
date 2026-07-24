import { proofOfDeliverySchema } from "@trafexa/api";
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
      const body = await parseJson(request, proofOfDeliverySchema, context);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        principal.client,
        "submit_proof_of_delivery",
        {
          p_organization_id: principal.organizationId,
          p_assignment_id: id,
          p_payload: body,
          p_actor_user_id: principal.actorUserId,
          p_idempotency_key: context.idempotencyKey,
        },
      );
      if (error) return rpcError(error, context, "pod_submit_failed");
      const payload = data as
        | { data?: { verification_status?: string }; verification_status?: string }
        | null;
      const verificationStatus =
        payload?.data?.verification_status ?? payload?.verification_status;
      return rpcJson(
        data,
        context,
        verificationStatus === "pending_scan" ? 202 : 201,
      );
    },
    true,
  );
}
