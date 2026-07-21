export function requireWorkerAuthorization(request: Request): Response | null {
  const token = Deno.env.get("TRAFEXA_WORKER_TOKEN");
  if (!token || request.headers.get("authorization") !== `Bearer ${token}`) {
    return Response.json({ error: { code: "unauthorized" } }, { status: 401 });
  }
  return null;
}

export async function responseExcerpt(
  response: Response,
  maximumBytes = 2048,
): Promise<string> {
  if (!response.body) return "";
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let length = 0;
  try {
    while (length < maximumBytes) {
      const { done, value } = await reader.read();
      if (done) break;
      const remaining = maximumBytes - length;
      chunks.push(value.slice(0, remaining));
      length += Math.min(value.length, remaining);
      if (value.length > remaining) break;
    }
  } finally {
    await reader.cancel().catch(() => undefined);
  }
  const joined = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    joined.set(chunk, offset);
    offset += chunk.length;
  }
  return new TextDecoder().decode(joined);
}

export function safeErrorCode(error: unknown): string {
  if (error instanceof DOMException && error.name === "AbortError")
    return "timeout";
  if (error instanceof TypeError) return "network_error";
  return "worker_error";
}
