# Trafexa

Trafexa är en multi-tenant, API-first plattform för transportorkestrering. Den kopplar ihop transportköpare, transportledning, förare, åkerier och befintliga ERP-, TMS- och WMS-flöden utan att kunden behöver ersätta sina kärnsystem.

## Arkitektur

```text
apps/web       Next.js kontrollcenter, portaler och API-routes
apps/mobile    Expo/React Native förarapp med offlinekö
packages/api   Validerade API-kontrakt och delade felmodeller
packages/domain Transportstatus, dispatch, pengar och matchningsregler
supabase       Postgres-migrationer, RLS/RBAC, RPC och Edge Functions
docs           Implementationsspecifikationer och OpenAPI 3.1
tests          Arkitektur-, säkerhets- och domänkontrakt
```

## Säker kärna

- Tenantisolering med RLS och databasdriven RBAC.
- Versionshanterad transport-state machine, workflow, dispatchpolicy och prisavtal.
- Deterministisk kvalificering där hårda krav filtreras före ranking.
- Transaktionssäker `dispatch.accept_offer` med radlås, idempotens och unik aktiv tilldelning.
- RPC-styrd offline-synk för förarstatusar; klienten får inte skriva kritiskt tillstånd direkt.
- Transactional outbox, signerade webhooks, retry, dead-letter och replay.
- Privata dokumentbuckets, versionshanterad POD och separata ekonomiska flöden.

## Krav

- Node.js 22 eller senare.
- Docker Desktop för lokal Supabase.
- VS Code rekommenderas; projektet innehåller tasks och extension-rekommendationer.

## Start i VS Code

```bash
code .
cp .env.example .env.local
npm ci
npm run supabase:start
npm run supabase:reset
npm run supabase:types
npm run doctor
npm run verify
npm run dev:web
```

Starta mobilappen i en andra terminal:

```bash
npm run dev:mobile
```

`npx supabase status` visar lokala URL:er och nycklar som ska läggas i `.env.local`.

## Verifiering

```bash
npm run test       # domän-, säkerhets-, migrations- och dokumentkontrakt
npm run typecheck  # samtliga workspaces
npm run build      # domain + API + Next.js production build
npm run verify     # alla tre i ordning
```

## Synk till Supabase

```bash
npx supabase login
npx supabase link --project-ref YOUR_PROJECT_REF
npx supabase db push
npx supabase functions deploy webhook-worker --no-verify-jwt
npx supabase functions deploy notification-worker --no-verify-jwt
```

Läs `docs/16-vscode-local-and-deploy.md` för fullständiga rsync-, Git- och driftskommandon. `docs/00-implementation-status.md` skiljer implementerad produktgrund från sådant som kräver externa leverantörer, produktionskonton eller pilotdata.
