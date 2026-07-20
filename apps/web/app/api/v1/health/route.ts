import { json } from "../../../../lib/http";
import { getRequestContext } from "../../../../lib/request-context";

export async function GET() {
  const context = await getRequestContext();
  return json({ service: "trafexa-api", status: "ok", version: "v1", timestamp: new Date().toISOString() }, context.requestId);
}
