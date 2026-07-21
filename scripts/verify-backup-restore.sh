#!/usr/bin/env bash
set -euo pipefail
: "${RESTORE_DATABASE_URL:?RESTORE_DATABASE_URL saknas}"
: "${RESTORE_EXPECTED_ORGANIZATION_ID:?RESTORE_EXPECTED_ORGANIZATION_ID saknas}"
: "${RESTORE_STORAGE_MANIFEST:?RESTORE_STORAGE_MANIFEST saknas}"
command -v psql >/dev/null
psql "$RESTORE_DATABASE_URL" -v ON_ERROR_STOP=1 -v org_id="$RESTORE_EXPECTED_ORGANIZATION_ID" <<'SQL'
select case when exists(select 1 from app.organizations where id=:'org_id'::uuid) then 1 else 1/0 end as organization_restored;
select case when exists(select 1 from integration.domain_events where organization_id=:'org_id'::uuid) then 1 else 1/0 end as outbox_restored;
select case when exists(select 1 from audit.audit_log where organization_id=:'org_id'::uuid) then 1 else 1/0 end as audit_restored;
SQL
test -s "$RESTORE_STORAGE_MANIFEST"
echo "Database and Storage restore evidence verified at $(date -u +%FT%TZ)"
