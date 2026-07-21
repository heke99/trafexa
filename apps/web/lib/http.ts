import { NextResponse } from "next/server";
import { apiError } from "@trafexa/api";

export function json(
  data: unknown,
  requestId: string,
  init: ResponseInit = {},
) {
  const response = NextResponse.json(data, init);
  response.headers.set("x-request-id", requestId);
  return response;
}

export function errorResponse(
  code: string,
  message: string,
  requestId: string,
  status: number,
  details: Record<string, unknown> = {},
) {
  return json(apiError(code, message, requestId, details), requestId, {
    status,
  });
}
