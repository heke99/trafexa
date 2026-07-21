import { startTrackingSessionSchema } from "@trafexa/api";
import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const body = await parseJson(
        request,
        startTrackingSessionSchema,
        context,
      );
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        principal.client,
        "start_tracking_session",
        {
          p_organization_id: principal.organizationId,
          p_assignment_id: body.assignmentId,
          p_device_id: body.deviceId,
          p_actor_user_id: principal.actorUserId,
        },
      );
      return error
        ? rpcError(error, context, "tracking_session_failed")
        : rpcJson(data, context, 201);
    },
    true,
  );
}
