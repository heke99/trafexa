import { driverAvailabilitySchema } from "@trafexa/api";
import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const body = await parseJson(request, driverAvailabilitySchema, context);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        principal.client,
        "set_driver_availability",
        {
          p_organization_id: principal.organizationId,
          p_status: body.status,
          p_available_until: body.availableUntil ?? null,
          p_actor_user_id: principal.actorUserId,
        },
      );
      return error
        ? rpcError(error, context, "availability_update_failed")
        : rpcJson(data, context);
    },
    true,
  );
}
