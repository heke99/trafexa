import { webhookSubscriptionSchema } from "@trafexa/api";
import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";
import { assertPublicHttpsUrl } from "@web/lib/ssrf";
export async function GET(request: Request) {
  return withPrincipal(request, async (principal, context) => {
    const { data, error } = await apiRpc(
      principal.client,
      "list_webhook_subscriptions",
      principalArgs(principal),
    );
    return error
      ? rpcError(error, context, "webhook_list_failed")
      : rpcJson(data, context);
  });
}
export async function POST(request: Request) {
  return withPrincipal(request, async (principal, context) => {
    const body = await parseJson(request, webhookSubscriptionSchema, context);
    if (body instanceof Response) return body;
    try {
      await assertPublicHttpsUrl(body.url);
    } catch {
      return rpcJson(
        {
          error: {
            code: "invalid_webhook_target",
            request_id: context.requestId,
          },
        },
        context,
        422,
      );
    }
    const { data, error } = await apiRpc(
      principal.client,
      "create_webhook_subscription",
      {
        ...principalArgs(principal),
        p_url: body.url,
        p_event_types: body.eventTypes,
        p_secret: body.secret,
        p_timeout_ms: body.timeoutMs,
      },
    );
    return error
      ? rpcError(error, context, "webhook_create_failed")
      : rpcJson(data, context, 201);
  });
}
