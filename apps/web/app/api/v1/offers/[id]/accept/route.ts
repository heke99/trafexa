import { acceptOfferSchema } from "@trafexa/api";
import { errorResponse, json } from "../../../../../../lib/http";
import { getRequestContext } from "../../../../../../lib/request-context";
import { createUserClient } from "../../../../../../lib/supabase";

export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  const context = await getRequestContext();
  const { id } = await params;
  const body: unknown = await request.json().catch(() => null);
  const parsed = acceptOfferSchema.safeParse(body);
  if (!parsed.success) return errorResponse("validation_failed", "The request payload is invalid.", context.requestId, 422, { issues: parsed.error.issues });

  const client = createUserClient(context.authorization);
  const { data, error } = await client.schema("dispatch").rpc("accept_offer", {
    p_offer_id: id,
    p_expected_version: parsed.data.expectedVersion,
    p_device_request_id: parsed.data.deviceRequestId
  });
  if (error) return errorResponse("offer_accept_failed", "The offer could not be accepted.", context.requestId, 409, { database: error.message });
  return json(data, context.requestId);
}
