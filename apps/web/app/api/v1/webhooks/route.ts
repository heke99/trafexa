import { errorResponse, json } from "../../../../lib/http";
import { getRequestContext } from "../../../../lib/request-context";
import { createUserClient } from "../../../../lib/supabase";

export async function GET() {
  const context = await getRequestContext();
  const client = createUserClient(context.authorization);
  const { data, error } = await client.schema("integration").from("webhook_subscriptions_public").select("id,url,event_types,is_active,created_at").order("created_at", { ascending: false });
  if (error) return errorResponse("webhook_list_failed", "Could not list webhook subscriptions.", context.requestId, 400, { database: error.code });
  return json({ data }, context.requestId);
}
