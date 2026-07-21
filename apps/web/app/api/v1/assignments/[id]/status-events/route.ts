import { assignmentEventCommandSchema } from "@trafexa/api";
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
      const { id } = await params;
      const body = await parseJson(
        request,
        assignmentEventCommandSchema,
        context,
      );
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        principal.client,
        "submit_assignment_event_command",
        {
          p_organization_id: principal.organizationId,
          p_assignment_id: id,
          p_client_event_id: body.clientEventId,
          p_event_type: body.eventType,
          p_to_status: body.toStatus,
          p_sequence_number: body.sequenceNumber,
          p_occurred_at_device: body.occurredAtDevice,
          p_expected_transport_version: body.expectedTransportVersion,
          p_payload: body.payload,
          p_actor_user_id: principal.actorUserId,
        },
      );
      return error
        ? rpcError(error, context, "assignment_event_failed")
        : rpcJson(
            data,
            context,
            (data as { accepted?: boolean } | null)?.accepted === true
              ? 202
              : 409,
          );
    },
    true,
  );
}
