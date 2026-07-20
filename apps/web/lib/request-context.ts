import { randomUUID } from "node:crypto";
import { headers } from "next/headers";

export interface RequestContext {
  requestId: string;
  correlationId: string;
  idempotencyKey: string | null;
  authorization: string | null;
  organizationId: string | null;
}

export async function getRequestContext(): Promise<RequestContext> {
  const requestHeaders = await headers();
  const requestId = requestHeaders.get("x-request-id") ?? `req_${randomUUID()}`;
  return {
    requestId,
    correlationId: requestHeaders.get("x-correlation-id") ?? requestId,
    idempotencyKey: requestHeaders.get("idempotency-key"),
    authorization: requestHeaders.get("authorization"),
    organizationId: requestHeaders.get("x-organization-id")
  };
}
