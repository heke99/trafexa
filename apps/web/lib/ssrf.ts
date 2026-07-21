import { resolve4, resolve6 } from "node:dns/promises";
import { isIP } from "node:net";

function forbiddenV4(address: string) {
  const p = address.split(".").map(Number);
  if (p.length !== 4) return true;
  const [a, b] = p as [number, number, number, number];
  return (
    a === 0 ||
    a === 10 ||
    a === 127 ||
    (a === 100 && b >= 64 && b <= 127) ||
    (a === 169 && b === 254) ||
    (a === 172 && b >= 16 && b <= 31) ||
    (a === 192 && b === 168) ||
    (a === 198 && (b === 18 || b === 19)) ||
    a >= 224
  );
}
function forbiddenV6(address: string) {
  const v = address.toLowerCase();
  return (
    v === "::" ||
    v === "::1" ||
    v.startsWith("fe80:") ||
    v.startsWith("fc") ||
    v.startsWith("fd") ||
    v.startsWith("ff")
  );
}
export async function assertPublicHttpsUrl(raw: string): Promise<void> {
  const url = new URL(raw);
  if (
    url.protocol !== "https:" ||
    url.username ||
    url.password ||
    (url.port && url.port !== "443")
  )
    throw new Error("invalid_webhook_target");
  const host = url.hostname.toLowerCase();
  if (
    host === "localhost" ||
    host.endsWith(".local") ||
    host.endsWith(".internal")
  )
    throw new Error("private_webhook_target");
  const type = isIP(host);
  const v4 = type === 4 ? [host] : await resolve4(host).catch(() => []);
  const v6 = type === 6 ? [host] : await resolve6(host).catch(() => []);
  if (v4.length + v6.length === 0)
    throw new Error("webhook_dns_resolution_failed");
  if (v4.some(forbiddenV4) || v6.some(forbiddenV6))
    throw new Error("private_webhook_target");
}
