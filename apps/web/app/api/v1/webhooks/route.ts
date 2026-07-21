import { json } from "@web/lib/http";
import { getRequestContext } from "@web/lib/request-context";
export function GET(request: Request) {
  const c = getRequestContext(request);
  return json(
    {
      error: {
        code: "endpoint_moved",
        message: "Use /api/v1/webhook-subscriptions.",
        request_id: c.requestId,
      },
    },
    c.requestId,
    { status: 410 },
  );
}
export function POST(request: Request) {
  return GET(request);
}
