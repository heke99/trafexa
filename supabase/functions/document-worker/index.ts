import { serviceClient } from "../_shared/supabase.ts";
import {
  requireWorkerAuthorization,
  safeErrorCode,
} from "../_shared/worker.ts";

async function sha256Hex(data: Uint8Array): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", data));
  return [...digest].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}
async function scanFile(
  data: Uint8Array,
  filename: string,
  mimeType: string,
): Promise<boolean> {
  const url = Deno.env.get("TRAFEXA_DOCUMENT_SCANNER_URL");
  const token = Deno.env.get("TRAFEXA_DOCUMENT_SCANNER_TOKEN");
  if (!url || !token) throw new Error("scanner_not_configured");
  const response = await fetch(url, {
    method: "POST",
    headers: {
      authorization: `Bearer ${token}`,
      "content-type": "application/octet-stream",
      "x-filename": filename,
      "x-mime-type": mimeType,
    },
    body: data,
  });
  if (!response.ok) throw new Error(`scanner_http_${response.status}`);
  const result = await response.json().catch(() => ({ clean: false }));
  return result.clean === true;
}
Deno.serve(async (request) => {
  const unauthorized = requireWorkerAuthorization(request);
  if (unauthorized) return unauthorized;
  const client = serviceClient();
  const workerId = `document-${crypto.randomUUID()}`;
  const { data: tasks, error } = await client
    .schema("api")
    .rpc("claim_document_tasks", { p_worker_id: workerId, p_limit: 25 });
  if (error)
    return Response.json({ error: { code: "claim_failed" } }, { status: 500 });
  let clean = 0,
    infected = 0,
    failed = 0;
  for (const task of tasks ?? []) {
    let isClean = false;
    let code: string | null = null;
    try {
      const { data, error: downloadError } = await client.storage
        .from(task.bucket)
        .download(task.object_path);
      if (downloadError || !data) throw new Error("storage_download_failed");
      const bytes = new Uint8Array(await data.arrayBuffer());
      if (bytes.byteLength !== Number(task.expected_size_bytes))
        throw new Error("size_mismatch");
      if ((await sha256Hex(bytes)) !== task.expected_checksum_sha256)
        throw new Error("checksum_mismatch");
      if (
        data.type &&
        task.expected_mime_type &&
        data.type !== task.expected_mime_type
      )
        throw new Error("mime_mismatch");
      isClean = await scanFile(
        bytes,
        task.object_path,
        task.expected_mime_type,
      );
      if (!isClean) code = "malware_detected";
    } catch (caught) {
      code =
        caught instanceof Error &&
        [
          "scanner_not_configured",
          "storage_download_failed",
          "size_mismatch",
          "checksum_mismatch",
          "mime_mismatch",
          "malware_detected",
        ].includes(caught.message)
          ? caught.message
          : safeErrorCode(caught);
    }
    const { error: completeError } = await client
      .schema("api")
      .rpc("complete_document_task", {
        p_queue_message_id: task.queue_message_id,
        p_document_version_id: task.document_version_id,
        p_clean: isClean,
        p_error_code: code,
      });
    if (completeError) failed++;
    else if (isClean) clean++;
    else if (code === "malware_detected") infected++;
    else failed++;
  }
  return Response.json({
    claimed: tasks?.length ?? 0,
    clean,
    infected,
    failed,
    worker_id: workerId,
  });
});
