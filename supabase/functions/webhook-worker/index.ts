import { decryptSecret } from "../_shared/crypto.ts";
import { signWebhook } from "../_shared/signature.ts";
import { serviceClient } from "../_shared/supabase.ts";

Deno.serve(async (request) => {
  const workerToken = Deno.env.get("TRAFEXA_WORKER_TOKEN");
  if (!workerToken || request.headers.get("authorization") !== `Bearer ${workerToken}`) {
    return new Response("Unauthorized", { status: 401 });
  }
  const encryptionKey = Deno.env.get("TRAFEXA_WEBHOOK_ENCRYPTION_KEY_BASE64");
  if (!encryptionKey) return new Response("Missing encryption key", { status: 500 });

  const client = serviceClient();
  await client.schema("integration").rpc("materialize_webhook_deliveries", { p_limit: 250 });
  const { data: deliveries, error } = await client.schema("integration").rpc("claim_webhook_deliveries", { p_worker_id: crypto.randomUUID(), p_limit: 25 });
  if (error) return Response.json({ error: error.message }, { status: 500 });

  let delivered = 0;
  let failed = 0;
  for (const delivery of deliveries ?? []) {
    const eventBody = JSON.stringify({
      id: delivery.event_id,
      type: delivery.event_type,
      version: String(delivery.event_version),
      created_at: delivery.created_at,
      organization_id: delivery.organization_id,
      resource_id: delivery.resource_id,
      request_id: delivery.request_id,
      data: delivery.payload
    });
    const timestamp = String(Math.floor(Date.now() / 1000));
    try {
      const secret = await decryptSecret(delivery.secret_ciphertext, encryptionKey);
      const signature = await signWebhook(secret, timestamp, eventBody);
      const controller = new AbortController();
      const timeout = setTimeout(() => controller.abort(), delivery.timeout_ms);
      const response = await fetch(delivery.target_url, {
        method: "POST",
        body: eventBody,
        signal: controller.signal,
        headers: {
          "content-type": "application/json",
          "x-webhook-id": delivery.event_id,
          "x-webhook-timestamp": timestamp,
          "x-webhook-signature": signature,
          "x-webhook-version": String(delivery.event_version),
          "x-request-id": delivery.request_id ?? delivery.event_id
        }
      });
      clearTimeout(timeout);
      const excerpt = (await response.text()).slice(0, 2000);
      const success = response.status >= 200 && response.status < 300;
      await client.schema("integration").rpc("complete_webhook_delivery", {
        p_delivery_id: delivery.delivery_id,
        p_success: success,
        p_response_status: response.status,
        p_response_headers: Object.fromEntries(response.headers.entries()),
        p_response_body_excerpt: excerpt,
        p_error_code: success ? null : "http_error"
      });
      success ? delivered++ : failed++;
    } catch (caught) {
      await client.schema("integration").rpc("complete_webhook_delivery", {
        p_delivery_id: delivery.delivery_id,
        p_success: false,
        p_error_code: caught instanceof Error ? caught.name : "network_error"
      });
      failed++;
    }
  }
  return Response.json({ claimed: deliveries?.length ?? 0, delivered, failed });
});
