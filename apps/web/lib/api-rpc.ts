import type { PostgrestError, SupabaseClient } from "@supabase/supabase-js";
import type { ApiPrincipal } from "./api-auth";

export interface RpcResult<T = unknown> {
  data: T | null;
  error: PostgrestError | null;
}

export function principalArgs(principal: ApiPrincipal) {
  return {
    p_organization_id: principal.organizationId,
    p_actor_user_id: principal.actorUserId,
    p_api_credential_id: principal.apiCredentialId,
  };
}

export async function apiRpc<T = unknown>(
  client: SupabaseClient,
  functionName: string,
  args: Record<string, unknown>,
): Promise<RpcResult<T>> {
  const result = await client.schema("api").rpc(functionName, args);
  return result as RpcResult<T>;
}

export interface MappedDatabaseError {
  code: string;
  status: number;
}

export function mapDatabaseError(
  error: PostgrestError | null,
): MappedDatabaseError {
  const message = error?.message ?? "database_request_failed";
  if (
    message.includes("permission_denied") ||
    message.includes("scope_denied") ||
    message.includes("principal_invalid")
  ) {
    return { code: "permission_denied", status: 403 };
  }
  if (message.includes("not_found") || error?.code === "P0002")
    return { code: "not_found", status: 404 };
  if (
    message.includes("version_conflict") ||
    message.includes("already_taken") ||
    message.includes("idempotency")
  ) {
    return { code: "conflict", status: 409 };
  }
  if (message.includes("rate_limit"))
    return { code: "rate_limit_exceeded", status: 429 };
  if (error?.code === "22023" || error?.code === "22P02")
    return { code: "validation_failed", status: 422 };
  return { code: "database_request_failed", status: 400 };
}
