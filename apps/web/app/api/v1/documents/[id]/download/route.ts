import { apiRpc, principalArgs } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
export async function GET(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(request, async (principal, context) => {
    const { id } = await params;
    const { data, error } = await apiRpc(
      principal.client,
      "get_document_download_target",
      { ...principalArgs(principal), p_document_id: id },
    );
    if (error) return rpcError(error, context, "document_download_failed");
    const target = data as { bucket?: string; object_path?: string } | null;
    if (!target?.bucket || !target.object_path)
      return rpcJson(
        {
          error: {
            code: "document_download_invalid",
            request_id: context.requestId,
          },
        },
        context,
        500,
      );
    const { data: signed, error: signedError } = await principal.client.storage
      .from(target.bucket)
      .createSignedUrl(target.object_path, 300);
    if (signedError || !signed)
      return rpcJson(
        {
          error: {
            code: "signed_download_failed",
            request_id: context.requestId,
          },
        },
        context,
        500,
      );
    return rpcJson(
      { ...target, signed_url: signed.signedUrl, expires_in: 300 },
      context,
    );
  });
}
