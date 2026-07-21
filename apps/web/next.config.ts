import path from "node:path";
import type { NextConfig } from "next";
const workspaceRoot = path.resolve(process.cwd(), "../..");
const isProduction = process.env.NODE_ENV === "production";
const apiOrigin = process.env.API_ALLOWED_ORIGIN ?? "https://app.trafexa.com";
const csp = [
  "default-src 'self'",
  "base-uri 'self'",
  "frame-ancestors 'none'",
  "object-src 'none'",
  "form-action 'self'",
  "img-src 'self' data: blob: https://*.supabase.co",
  "font-src 'self' data:",
  "style-src 'self' 'unsafe-inline'",
  "script-src 'self' 'unsafe-inline' 'unsafe-eval'",
  "connect-src 'self' https://*.supabase.co wss://*.supabase.co https://exp.host https://*.expo.dev",
  "worker-src 'self' blob:",
  "upgrade-insecure-requests",
].join("; ");
const nextConfig: NextConfig = {
  reactStrictMode: true,
  poweredByHeader: false,
  outputFileTracingRoot: workspaceRoot,
  transpilePackages: ["@trafexa/api", "@trafexa/domain"],
  turbopack: { root: workspaceRoot },
  experimental: { cpus: 1, optimizePackageImports: ["lucide-react"] },
  async headers() {
    return [
      {
        source: "/(.*)",
        headers: [
          { key: "Content-Security-Policy", value: csp },
          { key: "X-Content-Type-Options", value: "nosniff" },
          { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
          {
            key: "Permissions-Policy",
            value: "camera=(self), geolocation=(self), microphone=()",
          },
          { key: "X-Frame-Options", value: "DENY" },
          { key: "Cross-Origin-Opener-Policy", value: "same-origin" },
          { key: "Cross-Origin-Resource-Policy", value: "same-site" },
          ...(isProduction
            ? [
                {
                  key: "Strict-Transport-Security",
                  value: "max-age=63072000; includeSubDomains; preload",
                },
              ]
            : []),
        ],
      },
      {
        source: "/api/:path*",
        headers: [
          { key: "Access-Control-Allow-Origin", value: apiOrigin },
          {
            key: "Access-Control-Allow-Headers",
            value:
              "Authorization, Content-Type, X-API-Key, X-Organization-Id, X-Request-Id, X-Correlation-Id, Idempotency-Key",
          },
          {
            key: "Access-Control-Allow-Methods",
            value: "GET,POST,PATCH,PUT,DELETE,OPTIONS",
          },
          { key: "Vary", value: "Origin" },
          { key: "Cache-Control", value: "no-store" },
        ],
      },
    ];
  },
};
export default nextConfig;
