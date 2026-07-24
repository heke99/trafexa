import * as Crypto from "expo-crypto";
import { supabase } from "./supabase";
import { getDeviceId, getSelectedOrganizationId } from "./session";

function normalizeApiOrigin(value: string | undefined): string {
  if (!value) return "";
  return value.trim().replace(/\/+$/, "").replace(/\/api\/v1$/i, "");
}

function apiUrl(path: string): string {
  const origin = normalizeApiOrigin(process.env.EXPO_PUBLIC_TRAFEXA_API_BASE_URL);
  const normalizedPath = path.startsWith("/") ? path : `/${path}`;
  return `${origin}${normalizedPath}`;
}

if (!process.env.EXPO_PUBLIC_TRAFEXA_API_BASE_URL)
  console.warn("Trafexa mobile: EXPO_PUBLIC_TRAFEXA_API_BASE_URL is missing.");

export class TrafexaApiError extends Error {
  constructor(
    public readonly status: number,
    public readonly code: string,
    message = code,
    public readonly details: unknown = null,
  ) {
    super(message);
  }
}

export async function apiRequest<T>(
  path: string,
  init: RequestInit = {},
  options: {
    organizationRequired?: boolean;
    idempotencyKey?: string;
    timeoutMs?: number;
  } = {},
): Promise<T> {
  const { data } = await supabase.auth.getSession();
  const token = data.session?.access_token;
  if (!token) throw new TrafexaApiError(401, "authentication_required");
  const organizationId = await getSelectedOrganizationId();
  if ((options.organizationRequired ?? true) && !organizationId)
    throw new TrafexaApiError(400, "organization_required");

  const requestId = Crypto.randomUUID();
  const headers = new Headers(init.headers);
  headers.set("authorization", `Bearer ${token}`);
  headers.set("x-request-id", requestId);
  headers.set("x-correlation-id", requestId);
  headers.set("x-device-id", await getDeviceId());
  headers.set("x-trafexa-client", "mobile");
  if (init.body && !(init.body instanceof FormData) && !headers.has("content-type"))
    headers.set("content-type", "application/json");
  if (organizationId) headers.set("x-organization-id", organizationId);
  if (options.idempotencyKey)
    headers.set("idempotency-key", options.idempotencyKey);

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), options.timeoutMs ?? 20_000);
  try {
    const response = await fetch(apiUrl(path), {
      ...init,
      headers,
      signal: init.signal ?? controller.signal,
    });
    if (response.status === 204) return undefined as T;
    const payload = (await response.json().catch(() => null)) as
      | T
      | { error?: { code?: string; message?: string; detail?: string }; code?: string; detail?: string }
      | null;
    if (!response.ok) {
      const nested = payload && typeof payload === "object" && "error" in payload ? payload.error : undefined;
      const flat = payload && typeof payload === "object" ? payload : undefined;
      throw new TrafexaApiError(
        response.status,
        nested?.code ?? ("code" in (flat ?? {}) ? String(flat?.code) : "request_failed"),
        nested?.message ?? nested?.detail ?? ("detail" in (flat ?? {}) ? String(flat?.detail) : undefined),
        payload,
      );
    }
    return payload as T;
  } catch (error) {
    if (error instanceof TrafexaApiError) throw error;
    if (error instanceof Error && error.name === "AbortError")
      throw new TrafexaApiError(408, "request_timeout");
    throw error;
  } finally {
    clearTimeout(timeout);
  }
}
