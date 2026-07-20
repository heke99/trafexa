import { assignmentEventSchema } from "@trafexa/api";
import { errorResponse, json } from "../../../../../../lib/http";
import { getRequestContext } from "../../../../../../lib/request-context";
import { createUserClient } from "../../../../../../lib/supabase";

export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  const context = await getRequestContext();
  const { id } = await params;
  const body: unknown = await request.json().catch(() => null);
  const parsed = assignmentEventSchema.safeParse(body);
  if (!parsed.success) {
    return errorResponse("validation_failed", "The request payload is invalid.", context.requestId, 422, { issues: parsed.error.issues });
  }

  const client = createUserClient(context.authorization);
  const { data, error } = await client.schema("dispatch").rpc("submit_assignment_event", {
    p_assignment_id: id,
    p_event_type: parsed.data.eventType,
    p_client_event_id: parsed.data.clientEventId,
    p_device_id: parsed.data.deviceId,
    p_sequence_number: parsed.data.sequenceNumber,
    p_occurred_at_device: parsed.data.occurredAtDevice,
    p_payload_version: parsed.data.payloadVersion,
    p_payload: parsed.data.payload
  });
  if (error) {
    return errorResponse("assignment_event_failed", "The assignment event could not be processed.", context.requestId, 409, { database: error.message });
  }
  const accepted = Boolean(data?.accepted);
  return json(data, context.requestId, { status: accepted ? 202 : 409 });
}
