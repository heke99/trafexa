import { z } from "zod";
import { apiRpc } from "@web/lib/api-rpc";
import { parseJson } from "@web/lib/route-helpers";
import { rpcError, rpcJson, withPrincipal } from "@web/lib/route-execution";
const schema = z.object({ topic: z.string().min(3).max(300) });
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (p, c) => {
      if (!p.actorUserId) return rpcJson({ authorized: false }, c, 403);
      const body = await parseJson(request, schema, c);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        p.client,
        "authorize_realtime_topic",
        {
          p_organization_id: p.organizationId,
          p_actor_user_id: p.actorUserId,
          p_topic: body.topic,
        },
      );
      return error
        ? rpcError(error, c, "realtime_authorization_failed")
        : rpcJson({ authorized: Boolean(data) }, c);
    },
    true,
  );
}
