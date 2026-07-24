import { completeAssignmentSchema } from "@trafexa/api";
import { criticalApiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";

export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const body = await parseJson(request, completeAssignmentSchema, context);
    if (body instanceof Response) return body;
    const { data, error } = await criticalApiRpc(principal.client, "complete_assignment_command", {
      ...principalArgs(principal),
      p_assignment_id: id,
      p_expected_assignment_version: body.expectedAssignmentVersion,
      p_request_id: context.requestId,
      p_correlation_id: context.correlationId,
    });
    return error ? rpcError(error, context, "assignment_complete_failed") : rpcJson(data, context, data?.completed ? 200 : 409);
  });
}
