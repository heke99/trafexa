export function normalizeApiOrigin(value: string | undefined): string {
  if (!value) return "";
  const trimmed = value.trim().replace(/\/+$/, "");
  return trimmed.replace(/\/api\/v1$/i, "");
}

export function joinApiPath(origin: string, path: string): string {
  const normalizedOrigin = normalizeApiOrigin(origin);
  const normalizedPath = path.startsWith("/") ? path : `/${path}`;
  return `${normalizedOrigin}${normalizedPath}`;
}
