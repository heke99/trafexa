import { registerDeviceSchema } from "@trafexa/api";
import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";
export async function POST(request: Request) {
  return withPrincipal(
    request,
    async (principal, context) => {
      const body = await parseJson(request, registerDeviceSchema, context);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        principal.client,
        "register_device",
        {
          p_organization_id: principal.organizationId,
          p_actor_user_id: principal.actorUserId,
          p_device_id: body.deviceId,
          p_platform: body.platform,
          p_push_token: body.pushToken ?? null,
          p_app_version: body.appVersion ?? null,
          p_locale: body.locale ?? null,
          p_timezone: body.timezone ?? null,
        },
      );
      return error
        ? rpcError(error, context, "device_register_failed")
        : rpcJson(data, context, 201);
    },
    true,
  );
}
