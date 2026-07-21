import { prepareDocumentSchema } from "@trafexa/api";
import { apiRpc } from "@web/lib/api-rpc";
import { withPrincipal, rpcError, rpcJson } from "@web/lib/route-execution";
import { parseJson } from "@web/lib/route-helpers";
export async function POST(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return withPrincipal(
    request,
    async (principal, context) => {
      if (!context.idempotencyKey)
        return rpcJson(
          {
            error: {
              code: "idempotency_key_required",
              request_id: context.requestId,
            },
          },
          context,
          400,
        );
      const { id } = await params;
      const body = await parseJson(request, prepareDocumentSchema, context);
      if (body instanceof Response) return body;
      const { data, error } = await apiRpc(
        principal.client,
        "prepare_document_upload",
        {
          p_organization_id: principal.organizationId,
          p_assignment_id: id,
          p_document_type: body.documentType,
          p_filename: body.filename,
          p_mime_type: body.mimeType,
          p_size_bytes: body.sizeBytes,
          p_checksum_sha256: body.checksumSha256,
          p_actor_user_id: principal.actorUserId,
          p_idempotency_key: context.idempotencyKey,
        },
      );
      if (error) return rpcError(error, context, "document_prepare_failed");
      const prepared = data as { bucket?: string; object_path?: string } | null;
      if (!prepared?.bucket || !prepared.object_path)
        return rpcJson(
          {
            error: {
              code: "document_prepare_invalid",
              request_id: context.requestId,
            },
          },
          context,
          500,
        );
      const { data: signed, error: signedError } =
        await principal.client.storage
          .from(prepared.bucket)
          .createSignedUploadUrl(prepared.object_path);
      if (signedError || !signed)
        return rpcJson(
          {
            error: {
              code: "signed_upload_failed",
              request_id: context.requestId,
            },
          },
          context,
          500,
        );
      return rpcJson(
        {
          ...prepared,
          signed_upload: {
            path: signed.path,
            token: signed.token,
            signed_url: signed.signedUrl,
          },
        },
        context,
        201,
      );
    },
    true,
  );
}
