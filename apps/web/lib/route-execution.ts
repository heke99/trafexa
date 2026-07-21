import type { PostgrestError } from "@supabase/supabase-js";
import {
  authenticateRequest,
  authenticateUserOnly,
  type ApiPrincipal,
} from "./api-auth";
import { apiRpc, mapDatabaseError } from "./api-rpc";
import { errorResponse, json } from "./http";
import { getRequestContext, type RequestContext } from "./request-context";
import { authErrorResponse } from "./route-helpers";

function safeLog(entry: Record<string, unknown>) {
  console.info(JSON.stringify({ service: "trafexa-api", ...entry }));
}

export async function withPrincipal(
  request: Request,
  handler: (
    principal: ApiPrincipal,
    context: RequestContext,
  ) => Promise<Response>,
  userOnly = false,
): Promise<Response> {
  const started = Date.now();
  const context = getRequestContext(request);
  let principal: ApiPrincipal | null = null;
  let response: Response;
  try {
    principal = userOnly
      ? await authenticateUserOnly(context)
      : await authenticateRequest(context);
    response = await handler(principal, context);
  } catch (error) {
    response =
      authErrorResponse(error, context) ??
      errorResponse(
        "internal_error",
        "The request could not be completed.",
        context.requestId,
        500,
      );
  }
  const durationMs = Date.now() - started;
  safeLog({
    request_id: context.requestId,
    correlation_id: context.correlationId,
    organization_id: principal?.organizationId ?? null,
    route: new URL(request.url).pathname,
    method: request.method,
    status_code: response.status,
    duration_ms: durationMs,
    principal_type: principal?.apiCredentialId
      ? "api_key"
      : principal?.actorUserId
        ? "user"
        : "anonymous",
  });
  if (principal) {
    await apiRpc(principal.client, "record_request_metric", {
      p_organization_id: principal.organizationId,
      p_request_id: context.requestId,
      p_correlation_id: context.correlationId,
      p_route: new URL(request.url).pathname,
      p_method: request.method,
      p_status_code: response.status,
      p_duration_ms: durationMs,
      p_principal_type: principal.apiCredentialId ? "api_key" : "user",
    }).catch(() => undefined);
  }
  return response;
}

export function rpcError(
  error: PostgrestError | null,
  context: RequestContext,
  fallbackCode: string,
): Response {
  const mapped = mapDatabaseError(error);
  return errorResponse(
    mapped.code === "database_request_failed" ? fallbackCode : mapped.code,
    "The request could not be completed.",
    context.requestId,
    mapped.status,
  );
}

export function rpcJson(
  data: unknown,
  context: RequestContext,
  status = 200,
): Response {
  return json(data, context.requestId, { status });
}
