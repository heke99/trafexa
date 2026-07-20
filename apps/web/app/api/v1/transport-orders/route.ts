import { createHash } from "node:crypto";
import { createTransportOrderSchema } from "@trafexa/api";
import { errorResponse, json } from "../../../../lib/http";
import { getRequestContext } from "../../../../lib/request-context";
import { createUserClient } from "../../../../lib/supabase";

export async function GET(request: Request) {
  const context = await getRequestContext();
  const client = createUserClient(context.authorization);
  const url = new URL(request.url);
  const limit = Math.min(Number(url.searchParams.get("limit") ?? 50), 100);
  const { data, error } = await client.schema("app").from("transport_orders").select("*").order("created_at", { ascending: false }).limit(limit);
  if (error) return errorResponse("transport_list_failed", "Could not list transport orders.", context.requestId, 400, { database: error.code });
  return json({ data, meta: { limit } }, context.requestId);
}

export async function POST(request: Request) {
  const context = await getRequestContext();
  if (!context.organizationId) return errorResponse("organization_id_required", "X-Organization-Id is required.", context.requestId, 400);
  if (!context.idempotencyKey) return errorResponse("idempotency_key_required", "Idempotency-Key is required.", context.requestId, 400);

  const body: unknown = await request.json().catch(() => null);
  const parsed = createTransportOrderSchema.safeParse(body);
  if (!parsed.success) return errorResponse("validation_failed", "The request payload is invalid.", context.requestId, 422, { issues: parsed.error.issues });

  const payloadHash = createHash("sha256").update(JSON.stringify(parsed.data)).digest("hex");
  const client = createUserClient(context.authorization);
  const { data, error } = await client.schema("app").rpc("create_transport_order", {
    p_organization_id: context.organizationId,
    p_payload: parsed.data,
    p_idempotency_key: context.idempotencyKey,
    p_payload_hash: payloadHash,
    p_request_id: context.requestId,
    p_correlation_id: context.correlationId
  });
  if (error) {
    const status = error.message.includes("idempotency_payload_mismatch") ? 409 : 400;
    return errorResponse("transport_create_failed", "Could not create transport order.", context.requestId, status, { database: error.message });
  }
  return json(data, context.requestId, { status: 201 });
}
