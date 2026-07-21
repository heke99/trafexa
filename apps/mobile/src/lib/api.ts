import { supabase } from "./supabase";
import { getSelectedOrganizationId } from "./session";

const apiBaseUrl = process.env.EXPO_PUBLIC_TRAFEXA_API_BASE_URL;
if (!apiBaseUrl)
  console.warn("Trafexa mobile: EXPO_PUBLIC_TRAFEXA_API_BASE_URL is missing.");

export class TrafexaApiError extends Error {
  constructor(
    public readonly status: number,
    public readonly code: string,
    message = code,
  ) {
    super(message);
  }
}

export async function apiRequest<T>(
  path: string,
  init: RequestInit = {},
  options: { organizationRequired?: boolean; idempotencyKey?: string } = {},
): Promise<T> {
  const { data } = await supabase.auth.getSession();
  const token = data.session?.access_token;
  if (!token) throw new TrafexaApiError(401, "authentication_required");
  const organizationId = await getSelectedOrganizationId();
  if ((options.organizationRequired ?? true) && !organizationId)
    throw new TrafexaApiError(400, "organization_required");
  const headers = new Headers(init.headers);
  headers.set("authorization", `Bearer ${token}`);
  headers.set("content-type", "application/json");
  if (organizationId) headers.set("x-organization-id", organizationId);
  if (options.idempotencyKey)
    headers.set("idempotency-key", options.idempotencyKey);
  const response = await fetch(`${apiBaseUrl ?? ""}${path}`, {
    ...init,
    headers,
  });
  const payload = (await response.json().catch(() => null)) as
    T | { error?: { code?: string; message?: string } } | null;
  if (!response.ok) {
    const error =
      payload && typeof payload === "object" && "error" in payload
        ? payload.error
        : undefined;
    throw new TrafexaApiError(
      response.status,
      error?.code ?? "request_failed",
      error?.message,
    );
  }
  return payload as T;
}
