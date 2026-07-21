import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const { id } = await params;
      const { data, error } = await apiRpc(principal.client, "revoke_api_key", {
        p_organization_id: principal.organizationId,
        p_credential_id: id,
        p_actor_user_id: principal.actorUserId,
      });
      return error
        ? rpcError(error, context, "api_key_revoke_failed")
        : rpcJson(data, context);
    },
    true,
  );
}
