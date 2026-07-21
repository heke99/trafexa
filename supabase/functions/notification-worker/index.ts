import { serviceClient } from "../_shared/supabase.ts";
import {
  requireWorkerAuthorization,
  responseExcerpt,
  safeErrorCode,
} from "../_shared/worker.ts";

type Channel = "push" | "sms" | "email";

async function sendPush(
  address: string,
  eventType: string,
  payload: Record<string, unknown>,
) {
  const response = await fetch("https://exp.host/--/api/v2/push/send", {
    method: "POST",
    headers: { "content-type": "application/json", accept: "application/json" },
    body: JSON.stringify({
      to: address,
      sound: "default",
      title: eventType,
      body: String(payload.order_number ?? payload.message ?? eventType),
      data: payload,
    }),
  });
  if (!response.ok)
    throw new Error(
      `provider_http_${response.status}:${await responseExcerpt(response, 512)}`,
    );
}
async function sendHttpProvider(
  urlName: string,
  tokenName: string,
  address: string,
  eventType: string,
  locale: string,
  payload: Record<string, unknown>,
) {
  const url = Deno.env.get(urlName);
  const token = Deno.env.get(tokenName);
  if (!url || !token) throw new Error("provider_not_configured");
  const response = await fetch(url, {
    method: "POST",
    headers: {
      authorization: `Bearer ${token}`,
      "content-type": "application/json",
    },
    body: JSON.stringify({
      recipient: address,
      event_type: eventType,
      locale,
      payload,
    }),
  });
  if (!response.ok)
    throw new Error(
      `provider_http_${response.status}:${await responseExcerpt(response, 512)}`,
    );
}
async function deliver(
  channel: Channel,
  address: string,
  eventType: string,
  locale: string,
  payload: Record<string, unknown>,
) {
  if (channel === "push") return sendPush(address, eventType, payload);
  if (channel === "sms")
    return sendHttpProvider(
      "TRAFEXA_SMS_PROVIDER_URL",
      "TRAFEXA_SMS_PROVIDER_TOKEN",
      address,
      eventType,
      locale,
      payload,
    );
  return sendHttpProvider(
    "TRAFEXA_EMAIL_PROVIDER_URL",
    "TRAFEXA_EMAIL_PROVIDER_TOKEN",
    address,
    eventType,
    locale,
    payload,
  );
}

Deno.serve(async (request) => {
  const unauthorized = requireWorkerAuthorization(request);
  if (unauthorized) return unauthorized;
  const requested = new URL(request.url).searchParams.get("channel");
  const channels: Channel[] =
    requested && ["push", "sms", "email"].includes(requested)
      ? [requested as Channel]
      : ["push", "sms", "email"];
  const client = serviceClient();
  const workerId = `notification-${crypto.randomUUID()}`;
  let claimed = 0,
    delivered = 0,
    failed = 0;
  for (const channel of channels) {
    const { data, error } = await client
      .schema("api")
      .rpc("claim_notification_tasks", {
        p_channel: channel,
        p_worker_id: workerId,
        p_limit: 50,
      });
    if (error) {
      failed++;
      continue;
    }
    for (const task of data ?? []) {
      claimed++;
      let success = false;
      let code: string | null = null;
      try {
        await deliver(
          channel,
          task.recipient_address,
          task.event_type,
          task.locale,
          task.payload ?? {},
        );
        success = true;
      } catch (caught) {
        code =
          caught instanceof Error && caught.message.startsWith("provider_")
            ? caught.message.slice(0, 120)
            : safeErrorCode(caught);
      }
      const { error: completeError } = await client
        .schema("api")
        .rpc("complete_notification_task", {
          p_channel: channel,
          p_queue_message_id: task.queue_message_id,
          p_delivery_id: task.delivery_id,
          p_success: success,
          p_error_code: code,
        });
      if (completeError || !success) failed++;
      else delivered++;
    }
  }
  return Response.json({ claimed, delivered, failed, worker_id: workerId });
});
