# Trafexa – leverans 2026-07-20

## Levererad produktgrund

- npm-workspace-monorepo för webb, mobil, API och domänlogik.
- Next.js 16 kontrollcenter, inloggning, onboarding och modulportaler.
- Expo/React Native förarapp med erbjudanden, aktivt uppdrag och offlinekö.
- Supabase/Postgres-domäner för tenant, RBAC, fleet, transport, workflow, dispatch, tracking, dokument, ekonomi, integration och audit.
- Transaktionssäker första giltiga acceptans med radlås, idempotens och unik aktiv tilldelning.
- Transaktionell status-RPC för mobil offline-synk.
- Transactional outbox, webhookworker, HMAC-signering, retry, dead-letter och replay.
- OpenAPI 3.1, implementationsdokument, VS Code tasks och GitHub CI.

## Genomförd verifiering

```text
npm ci --ignore-scripts             GODKÄND
npm run test                        16/16 GODKÄNDA
npm run typecheck                   GODKÄND, alla workspaces
npm run build                       GODKÄND, Next.js production build
PostgreSQL syntaxparse              10/10 migrationer GODKÄNDA
Supabase CLI                        2.109.1 verifierad
```

## Miljöbegränsning

Denna körmiljö saknar Docker/Postgres. Därför har `supabase db reset` inte kunnat köras här. SQL-filerna är syntaxparsade och kontraktstestade, men en faktisk lokal migrationskörning ska göras som första steg på utvecklingsdatorn med Docker Desktop.

## Produktionsgräns

Externa leverantörer och driftmoment—karttjänst, SMS/e-post/push, Apple/Google-distribution, SSO, virusskanning, kundspecifika ERP/TMS/WMS-adaptrar, PITR och återställningsövning—kräver konton, nycklar, avtal och pilotkonfiguration. Dessa är medvetet adapteriserade och dokumenterade, inte fabricerade med falska produktionsuppgifter.
