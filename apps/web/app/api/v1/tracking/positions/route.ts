import { driverPositionSchema } from "@trafexa/api";
import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const body = await parseJson(request, driverPositionSchema, context);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        principal.client,
        "ingest_driver_position",
        {
          p_organization_id: principal.organizationId,
          p_tracking_session_id: body.trackingSessionId,
          p_sequence_number: body.sequenceNumber,
          p_longitude: body.longitude,
          p_latitude: body.latitude,
          p_heading: body.heading ?? null,
          p_speed_kmh: body.speedKmh ?? null,
          p_accuracy_m: body.accuracyM ?? null,
          p_occurred_at: body.occurredAt,
          p_actor_user_id: principal.actorUserId,
          p_metadata: body.metadata,
        },
      );
      return error
        ? rpcError(error, context, "position_ingest_failed")
        : rpcJson(data, context, 202);
    },
    true,
  );
}
