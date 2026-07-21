import { getRequestContext } from "@web/lib/request-context";
import { json } from "@web/lib/http";
export function GET(request: Request) {
  const c = getRequestContext(request);
  return json(
    {
      status: "alive",
      service: "trafexa-api",
      timestamp: new Date().toISOString(),
    },
    c.requestId,
  );
}
