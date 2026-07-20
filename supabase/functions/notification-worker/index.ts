import { serviceClient } from "../_shared/supabase.ts";

Deno.serve(async (request) => {
  const workerToken = Deno.env.get("TRAFEXA_WORKER_TOKEN");
  if (!workerToken || request.headers.get("authorization") !== `Bearer ${workerToken}`) return new Response("Unauthorized", { status: 401 });
  const client = serviceClient();
  const { data, error } = await client.schema("app").from("notification_deliveries").select("id,channel,payload,recipient_address,user_id").in("status", ["pending", "retrying"]).lte("next_attempt_at", new Date().toISOString()).limit(50);
  if (error) return Response.json({ error: error.message }, { status: 500 });
  // Provider adapters are intentionally isolated. Add Expo Push, SMS and email adapters here.
  return Response.json({ pending: data?.length ?? 0, processed: 0, reason: "provider_adapters_not_configured" });
});
