import { z } from "zod";
import { apiRpc } from "@web/lib/api-rpc";
import { parseJson } from "@web/lib/route-helpers";
import { rpcError, rpcJson, withPrincipal } from "@web/lib/route-execution";
const schema = z.object({
  stepKey: z.enum([
    "company",
    "locale_region",
    "operations",
    "workflows",
    "dispatch",
    "integrations",
    "communications",
    "resources",
    "activation_test",
  ]),
  payload: z.record(z.string(), z.unknown()),
  complete: z.boolean().default(false),
});
export async function GET(request: Request) {
  return withPrincipal(
    request,
    async (p, c) => {
      if (!p.actorUserId)
        return rpcJson(
          {
            error: {
              code: "user_authentication_required",
              request_id: c.requestId,
            },
          },
          c,
          403,
        );
      const { data, error } = await apiRpc(p.client, "get_onboarding", {
        p_organization_id: p.organizationId,
        p_actor_user_id: p.actorUserId,
      });
      return error
        ? rpcError(error, c, "onboarding_read_failed")
        : rpcJson(data, c);
    },
    true,
  );
}
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (p, c) => {
      if (!p.actorUserId)
        return rpcJson(
          {
            error: {
              code: "user_authentication_required",
              request_id: c.requestId,
            },
          },
          c,
          403,
        );
      const body = await parseJson(request, schema, c);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(p.client, "save_onboarding_step", {
        p_organization_id: p.organizationId,
        p_step_key: body.stepKey,
        p_payload: body.payload,
        p_mark_complete: body.complete,
        p_actor_user_id: p.actorUserId,
      });
      return error
        ? rpcError(error, c, "onboarding_save_failed")
        : rpcJson(data, c);
    },
    true,
  );
}
