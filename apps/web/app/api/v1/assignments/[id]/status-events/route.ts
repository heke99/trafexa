import { assignmentEventCommandSchema } from "@trafexa/api";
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
      const body = await parseJson(request, assignmentEventCommandSchema, context);
      if (body instanceof Response) return body;
      if (!principal.actorUserId)
        return rpcJson({ error: { code: "user_authentication_required" } }, context, 403);
      const { data, error } = await criticalApiRpc(
        principal.client,
        "submit_assignment_event_command",
        {
          p_organization_id: principal.organizationId,
          p_assignment_id: id,
          p_event_type: body.eventType,
          p_client_event_id: body.clientEventId,
          p_device_id: body.deviceId,
          p_sequence_number: body.sequenceNumber,
          p_stop_id: body.stopId,
          p_occurred_at_device: body.occurredAtDevice,
          p_expected_assignment_version: body.expectedAssignmentVersion,
          p_payload_schema_version: body.payloadSchemaVersion,
          p_payload: body.payload,
          p_actor_user_id: principal.actorUserId,
          p_request_id: context.requestId,
          p_correlation_id: context.correlationId,
        },
      );
      return error
        ? rpcError(error, context, "assignment_event_failed")
        : rpcJson(data, context, data?.accepted ? 202 : 409);
    },
    true,
  );
}
