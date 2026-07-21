import { createServiceClient } from "@web/lib/supabase";
import { apiRpc } from "@web/lib/api-rpc";
import { getRequestContext } from "@web/lib/request-context";
import { json } from "@web/lib/http";
export async function GET(request: Request) {
  const c = getRequestContext(request);
  try {
    const { data, error } = await apiRpc(
      createServiceClient(),
      "dependency_readiness",
      {},
    );
    if (error)
      return json({ status: "not_ready" }, c.requestId, { status: 503 });
    const ready = Boolean((data as { ready?: boolean } | null)?.ready);
    return json(
      { status: ready ? "ready" : "not_ready", checks: data },
      c.requestId,
      { status: ready ? 200 : 503 },
    );
  } catch {
    return json({ status: "not_ready" }, c.requestId, { status: 503 });
  }
}
