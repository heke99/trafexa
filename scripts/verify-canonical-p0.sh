#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

cleanup() {
  npx --yes supabase stop --no-backup >/dev/null 2>&1 || true
}
trap cleanup EXIT

echo "[1/10] Installing locked dependencies"
npm ci

echo "[2/10] Running contract and regression tests"
npm test

echo "[3/10] Starting local Supabase"
npx --yes supabase start

echo "[4/10] Resetting database from all migrations"
npx --yes supabase db reset --local

echo "[5/10] Running pgTAP database tests"
npx --yes supabase test db

echo "[6/10] Generating canonical database types"
npx --yes supabase gen types typescript --local > packages/api/src/database.types.ts
if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git diff --exit-code -- packages/api/src/database.types.ts
fi

echo "[7/10] Running TypeScript checks"
npm run typecheck

echo "[8/10] Verifying SQL, OpenAPI, route parity and security"
npm run sql:check
npm run openapi:check
npm run routes:check
npm run security:check

echo "[9/10] Building production applications"
npm run build
npm run expo:check

echo "[10/10] Canonical P0 verification passed"
