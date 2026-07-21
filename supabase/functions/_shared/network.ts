function isForbiddenIpv4(address: string): boolean {
  const parts = address.split(".").map(Number);
  if (
    parts.length !== 4 ||
    parts.some((part) => !Number.isInteger(part) || part < 0 || part > 255)
  )
    return true;
  const [a, b] = parts as [number, number, number, number];
  return (
    a === 0 ||
    a === 10 ||
    a === 127 ||
    (a === 100 && b >= 64 && b <= 127) ||
    (a === 169 && b === 254) ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 0) ||
    (a === 192 && b === 168) ||
    (a === 198 && (b === 18 || b === 19)) ||
    a >= 224
  );
}

function isForbiddenIpv6(address: string): boolean {
  const value = address.toLowerCase();
  return (
    value === "::" ||
    value === "::1" ||
    value.startsWith("fe80:") ||
    value.startsWith("fc") ||
    value.startsWith("fd") ||
    value.startsWith("ff")
  );
}

export async function validatePublicHttpsTarget(rawUrl: string): Promise<URL> {
  const url = new URL(rawUrl);
  if (url.protocol !== "https:" || url.username || url.password)
    throw new Error("invalid_webhook_target");
  if (url.port && url.port !== "443") throw new Error("forbidden_webhook_port");
  const hostname = url.hostname.toLowerCase();
  if (
    hostname === "localhost" ||
    hostname.endsWith(".local") ||
    hostname.endsWith(".internal")
  )
    throw new Error("private_webhook_target");

  const literalV4 = /^\d+\.\d+\.\d+\.\d+$/.test(hostname) ? [hostname] : [];
  const literalV6 = hostname.includes(":")
    ? [hostname.replace(/^\[|\]$/g, "")]
    : [];
  const ipv4 = literalV4.length
    ? literalV4
    : await Deno.resolveDns(hostname, "A").catch(() => []);
  const ipv6 = literalV6.length
    ? literalV6
    : await Deno.resolveDns(hostname, "AAAA").catch(() => []);
  if (ipv4.length + ipv6.length === 0)
    throw new Error("webhook_dns_resolution_failed");
  if (ipv4.some(isForbiddenIpv4) || ipv6.some(isForbiddenIpv6))
    throw new Error("private_webhook_target");
  return url;
}
