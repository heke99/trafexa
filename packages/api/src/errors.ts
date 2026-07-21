export interface ApiErrorBody {
  error: {
    code: string;
    message: string;
    request_id: string;
    details: Record<string, unknown>;
  };
}

export function apiError(
  code: string,
  message: string,
  requestId: string,
  details: Record<string, unknown> = {},
): ApiErrorBody {
  return { error: { code, message, request_id: requestId, details } };
}
