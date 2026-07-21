import { authenticateUserIdentity } from "@web/lib/api-auth";
import { apiRpc } from "@web/lib/api-rpc";
import { errorResponse } from "@web/lib/http";
import { getRequestContext } from "@web/lib/request-context";
import { rpcError, rpcJson } from "@web/lib/route-execution";
import { authErrorResponse } from "@web/lib/route-helpers";
export async function GET(request: Request) {
  const context = getRequestContext(request);
  try {
    const identity = await authenticateUserIdentity(context);
    const { data, error } = await apiRpc(
      identity.client,
      "list_user_organizations",
      { p_actor_user_id: identity.userId },
    );
    return error
      ? rpcError(error, context, "workspace_list_failed")
      : rpcJson(data, context);
  } catch (error) {
    return (
      authErrorResponse(error, context) ??
      errorResponse(
        "internal_error",
        "The request could not be completed.",
        context.requestId,
        500,
      )
    );
  }
}
