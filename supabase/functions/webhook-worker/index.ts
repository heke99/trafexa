import { signWebhook } from "../_shared/signature.ts";
import { validatePublicHttpsTarget } from "../_shared/network.ts";
import { serviceClient } from "../_shared/supabase.ts";
import {
  requireWorkerAuthorization,
  responseExcerpt,
  safeErrorCode,
} from "../_shared/worker.ts";

Deno.serve(async (request) => {
  const unauthorized = requireWorkerAuthorization(request);
  if (unauthorized) return unauthorized;
  const client = serviceClient();
  const workerId = `webhook-${crypto.randomUUID()}`;
  await client
    .schema("integration")
    .rpc("materialize_webhook_deliveries", { p_limit: 250 });
  const { data: deliveries, error } = await client
    .schema("api")
    .rpc("claim_webhook_tasks", { p_worker_id: workerId, p_limit: 25 });
  if (error)
    return Response.json({ error: { code: "claim_failed" } }, { status: 500 });

  let delivered = 0;
  let failed = 0;
  for (const delivery of deliveries ?? []) {
    const eventBody = JSON.stringify({
      id: delivery.event_id,
      type: delivery.event_type,
      version: String(delivery.event_version),
      created_at: delivery.occurred_at,
      organization_id: delivery.organization_id,
      resource_id: delivery.aggregate_id,
      request_id: delivery.request_id,
      data: delivery.payload,
    });
    const timestamp = String(Math.floor(Date.now() / 1000));
    let responseStatus: number | null = null;
    let headers: Record<string, string> = {};
    let excerpt = "";
    let success = false;
    let errorCode: string | null;
    try {
      if (!delivery.decrypted_secret) throw new Error("vault_secret_missing");
      const target = await validatePublicHttpsTarget(delivery.url);
      const signature = await signWebhook(
        delivery.decrypted_secret,
        timestamp,
        eventBody,
      );
      const controller = new AbortController();
      const timeout = setTimeout(
        () => controller.abort(),
        Math.min(Number(delivery.timeout_ms ?? 10000), 30000),
      );
      try {
        const response = await fetch(target, {
          method: "POST",
          redirect: "error",
          body: eventBody,
          signal: controller.signal,
          headers: {
            "content-type": "application/json",
            "user-agent": "Trafexa-Webhook/1.0",
            "x-webhook-id": delivery.event_id,
            "x-webhook-timestamp": timestamp,
            "x-webhook-signature": signature,
            "x-webhook-version": String(delivery.event_version),
            "x-request-id": delivery.request_id ?? delivery.event_id,
          },
        });
        responseStatus = response.status;
        headers = Object.fromEntries(
          [...response.headers.entries()].filter(([key]) =>
            ["content-type", "retry-after", "x-request-id"].includes(
              key.toLowerCase(),
            ),
          ),
        );
        excerpt = await responseExcerpt(response);
        success = response.status >= 200 && response.status < 300;
        errorCode = success ? null : "http_error";
      } finally {
        clearTimeout(timeout);
      }
    } catch (caught) {
      errorCode =
        caught instanceof Error &&
        [
          "invalid_webhook_target",
          "forbidden_webhook_port",
          "private_webhook_target",
          "webhook_dns_resolution_failed",
          "vault_secret_missing",
        ].includes(caught.message)
          ? caught.message
          : safeErrorCode(caught);
    }

    const { error: completeError } = await client
      .schema("api")
      .rpc("complete_webhook_task", {
        p_queue_message_id: delivery.queue_message_id,
        p_delivery_id: delivery.delivery_id,
        p_success: success,
        p_response_status: responseStatus,
        p_response_headers: headers,
        p_response_body_excerpt: excerpt,
        p_error_code: errorCode,
      });
    if (completeError) failed++;
    else if (success) delivered++;
    else failed++;
  }
  return Response.json({
    claimed: deliveries?.length ?? 0,
    delivered,
    failed,
    worker_id: workerId,
  });
});
