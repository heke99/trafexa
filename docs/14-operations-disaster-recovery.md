# Drift- och katastrofplan

## Observability

Alla API-anrop och domänflöden bär `request_id`, `correlation_id`, event-ID och transport-ID. Loggar är strukturerade och får inte innehålla secrets eller full känslig payload. Dashboards täcker API-latens, fel, DB-connectioner, queue lag, dispatchtid, GPS-ingest, webhook success rate och dead-letter.

## Backup

- Supabase PITR och schemalagd logisk backup.
- Separat versionshanterad backup av privata Storage-buckets.
- Krypterad export av konfiguration och webhookmetadata.
- Restoreövning minst kvartalsvis och före större migrationsvåg.

## Målvärden

- API p95 < 500 ms.
- acceptans-RPC < 1 sekund.
- dispatchstart < 3 sekunder för pilotvolym.
- upptid 99,9 %.
- RPO ≤ 15 minuter.
- RTO ≤ 2 timmar.

## Runbooks

Korrupt migration, felaktig massuppdatering, regionfel, förlorade queue-meddelanden, webhookstorm, kartleverantör nere, pushproblem, authincident och cross-tenant-misstanke. Cross-tenant-misstanke stoppar berörd yta omedelbart och utlöser incidentprocess.
