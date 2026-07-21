import { apiKeyCreateSchema } from "@trafexa/api";
import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";
export async function GET(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const { data, error } = await apiRpc(principal.client, "list_api_keys", {
        p_organization_id: principal.organizationId,
        p_actor_user_id: principal.actorUserId,
      });
      return error
        ? rpcError(error, context, "api_key_list_failed")
        : rpcJson(data, context);
    },
    true,
  );
}
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const body = await parseJson(request, apiKeyCreateSchema, context);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(principal.client, "create_api_key", {
        p_organization_id: principal.organizationId,
        p_name: body.name,
        p_scopes: body.scopes,
        p_rate_limit_per_minute: body.rateLimitPerMinute,
        p_expires_at: body.expiresAt ?? null,
        p_actor_user_id: principal.actorUserId,
      });
      return error
        ? rpcError(error, context, "api_key_create_failed")
        : rpcJson(data, context, 201);
    },
    true,
  );
}
