const CALLBACK_PATHS = [
  /^\/onboarding(?:\/.*)?$/,
  /^\/control-center$/,
  /^\/invite\/[A-Za-z0-9_-]+$/,
  /^\/reset-password$/,
];

const APP_PATHS = [
  ...CALLBACK_PATHS,
  /^\/(?:transports|dispatch|fleet|carriers|customers|documents|billing|integrations|settings)(?:\/.*)?$/,
];

function decoded(value: string): string | null {
  let current = value;
  try {
    for (let attempt = 0; attempt < 3; attempt += 1) {
      const next = decodeURIComponent(current);
      if (next === current) break;
      current = next;
    }
    return current;
  } catch {
    return null;
  }
}

export function safeInternalPath(
  value: string | null | undefined,
  fallback: string,
  mode: "callback" | "app" = "callback",
): string {
  if (!value) return fallback;
  const candidate = decoded(value);
  if (!candidate) return fallback;
  if (!candidate.startsWith("/") || candidate.startsWith("//")) return fallback;
  if (candidate.includes("\\") || /[\u0000-\u001f]/.test(candidate)) return fallback;
  if (/^[^?#]*:\/\//.test(candidate) || /^\/+(?:javascript|data):/i.test(candidate)) return fallback;
  const pathname = candidate.split(/[?#]/, 1)[0] ?? candidate;
  const allowlist = mode === "app" ? APP_PATHS : CALLBACK_PATHS;
  return allowlist.some((pattern) => pattern.test(pathname)) ? candidate : fallback;
}
