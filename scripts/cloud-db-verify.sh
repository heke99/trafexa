#!/usr/bin/env bash
set -euo pipefail
: "${SUPABASE_ACCESS_TOKEN:?SUPABASE_ACCESS_TOKEN saknas}"
: "${SUPABASE_PROJECT_REF:?SUPABASE_PROJECT_REF saknas}"
: "${SUPABASE_DB_PASSWORD:?SUPABASE_DB_PASSWORD saknas}"
: "${SUPABASE_DB_URL:?SUPABASE_DB_URL saknas}"
npx --yes supabase link --project-ref "$SUPABASE_PROJECT_REF" --password "$SUPABASE_DB_PASSWORD"
npx --yes supabase db push --linked --include-all
pg_prove --dbname "$SUPABASE_DB_URL" supabase/tests/*.sql
