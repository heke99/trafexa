import { json } from "@web/lib/http";
import { getRequestContext } from "@web/lib/request-context";
export function GET(request: Request) {
  const context = getRequestContext(request);
  return json(
    {
      service: "trafexa-api",
      status: "ok",
      version: "v1",
      timestamp: new Date().toISOString(),
    },
    context.requestId,
  );
}
