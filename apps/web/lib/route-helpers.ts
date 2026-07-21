import type { ZodType } from "zod";
import { ApiAuthError } from "./api-auth";
import { errorResponse } from "./http";
import type { RequestContext } from "./request-context";

export async function parseJson<T>(
  request: Request,
  schema: ZodType<T>,
  context: RequestContext,
): Promise<T | Response> {
  const contentLength = Number(request.headers.get("content-length") ?? "0");
  if (contentLength > 1_048_576)
    return errorResponse(
      "payload_too_large",
      "The request payload is too large.",
      context.requestId,
      413,
    );
  const body: unknown = await request.json().catch(() => null);
  const result = schema.safeParse(body);
  if (!result.success) {
    return errorResponse(
      "validation_failed",
      "The request payload is invalid.",
      context.requestId,
      422,
      {
        issues: result.error.issues.map((issue) => ({
          path: issue.path.join("."),
          code: issue.code,
          message: issue.message,
        })),
      },
    );
  }
  return result.data;
}

export function authErrorResponse(
  error: unknown,
  context: RequestContext,
): Response | null {
  if (!(error instanceof ApiAuthError)) return null;
  return errorResponse(
    error.code,
    "The request could not be authenticated or authorized.",
    context.requestId,
    error.status,
  );
}
