import type { SupabaseClient } from "@supabase/supabase-js";
import { createServiceClient } from "./supabase";
import type { RequestContext } from "./request-context";

export interface ApiPrincipal {
  organizationId: string;
  actorUserId: string | null;
  apiCredentialId: string | null;
  scopes: string[];
  client: SupabaseClient;
  context: RequestContext;
}

export class ApiAuthError extends Error {
  constructor(
    public readonly code: string,
    public readonly status: number,
    message = code,
  ) {
    super(message);
  }
}

function bearerToken(context: RequestContext): string | null {
  const value = context.authorization;
  if (!value?.startsWith("Bearer ")) return null;
  const token = value.slice(7).trim();
  return token.startsWith("tfk_") ? null : token;
}

export async function authenticateUserIdentity(
  context: RequestContext,
): Promise<{ userId: string; client: SupabaseClient }> {
  const client = createServiceClient();
  const token = bearerToken(context);
  if (!token) throw new ApiAuthError("authentication_required", 401);
  const { data, error } = await client.auth.getUser(token);
  if (error || !data.user) throw new ApiAuthError("invalid_access_token", 401);
  return { userId: data.user.id, client };
}

export async function authenticateRequest(
  context: RequestContext,
): Promise<ApiPrincipal> {
  const client = createServiceClient();

  if (context.apiKey) {
    const { data, error } = await client
      .schema("api")
      .rpc("authenticate_api_key", {
        p_api_key: context.apiKey,
      });
    if (error?.message.includes("rate_limit_exceeded")) {
      throw new ApiAuthError("rate_limit_exceeded", 429);
    }
    if (error || !data || typeof data !== "object") {
      throw new ApiAuthError("invalid_api_key", 401);
    }
    const result = data as Record<string, unknown>;
    const organizationId = String(result.organization_id ?? "");
    const credentialId = String(result.credential_id ?? "");
    if (!organizationId || !credentialId)
      throw new ApiAuthError("invalid_api_key", 401);
    if (context.organizationId && context.organizationId !== organizationId) {
      throw new ApiAuthError("organization_mismatch", 403);
    }
    return {
      organizationId,
      actorUserId: null,
      apiCredentialId: credentialId,
      scopes: Array.isArray(result.scopes) ? result.scopes.map(String) : [],
      client,
      context,
    };
  }

  const token = bearerToken(context);
  if (!token) throw new ApiAuthError("authentication_required", 401);
  if (!context.organizationId)
    throw new ApiAuthError("organization_id_required", 400);
  const { data, error } = await client.auth.getUser(token);
  if (error || !data.user) throw new ApiAuthError("invalid_access_token", 401);
  const rate = await client.schema("api").rpc("consume_user_rate_limit", {
    p_organization_id: context.organizationId,
    p_actor_user_id: data.user.id,
    p_limit: 600,
  });
  if (rate.error?.message.includes("rate_limit_exceeded"))
    throw new ApiAuthError("rate_limit_exceeded", 429);
  if (rate.error)
    throw new ApiAuthError("organization_membership_required", 403);
  return {
    organizationId: context.organizationId,
    actorUserId: data.user.id,
    apiCredentialId: null,
    scopes: [],
    client,
    context,
  };
}

export async function authenticateUserOnly(
  context: RequestContext,
): Promise<ApiPrincipal> {
  const principal = await authenticateRequest(context);
  if (!principal.actorUserId)
    throw new ApiAuthError("user_authentication_required", 403);
  return principal;
}
