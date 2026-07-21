import { randomUUID } from "node:crypto";

export interface RequestContext {
  requestId: string;
  correlationId: string;
  idempotencyKey: string | null;
  authorization: string | null;
  apiKey: string | null;
  organizationId: string | null;
  ipAddress: string | null;
  userAgent: string | null;
}

export function getRequestContext(request: Request): RequestContext {
  const requestId =
    request.headers.get("x-request-id") ?? `req_${randomUUID()}`;
  const authorization = request.headers.get("authorization");
  const bearer = authorization?.startsWith("Bearer ")
    ? authorization.slice(7).trim()
    : null;
  const explicitApiKey = request.headers.get("x-api-key");
  return {
    requestId,
    correlationId: request.headers.get("x-correlation-id") ?? requestId,
    idempotencyKey: request.headers.get("idempotency-key"),
    authorization,
    apiKey: explicitApiKey ?? (bearer?.startsWith("tfk_") ? bearer : null),
    organizationId: request.headers.get("x-organization-id"),
    ipAddress:
      request.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ?? null,
    userAgent: request.headers.get("user-agent"),
  };
}
