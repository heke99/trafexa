# Trafexa

Trafexa är en multi-tenant, API-first plattform för transportorkestrering. Den kopplar ihop transportköpare, transportledning, förare, åkerier och befintliga ERP-, TMS- och WMS-flöden utan att kunden behöver ersätta sina kärnsystem.

## Produktionsarkitektur

```text
Supabase Cloud Development
Supabase Cloud CI/Test
Supabase Cloud Staging
Supabase Cloud Production
```

Det normala utvecklings- och leveransflödet använder inte Docker. Varje miljö är ett separat Supabase Cloud-projekt. Databasmigrationer verifieras först i ett isolerat CI/Test-projekt och flyttas därefter till staging och produktion.

```text
apps/web        Next.js kontrollcenter, portaler och versionerat API
apps/mobile     Expo/React Native förarapp med autentisering och offlinekö
packages/api    Validerade API-kontrakt och delade felmodeller
packages/domain Transportstatus, dispatch, pengar och matchningsregler
supabase        Postgres-migrationer, RLS/RBAC, queues, cron och Edge Functions
docs            Implementationsspecifikationer och OpenAPI 3.1
tests           Domän-, route-, databas- och säkerhetskontrakt
```

## Kom igång

1. Skapa ett separat Supabase Cloud Development-projekt.
2. Kopiera `.env.example` till `.env.local` och fyll i utvecklingsprojektets nycklar.
3. Länka CLI:n och kör migrationerna.

```bash
cp .env.example .env.local
npm ci
export SUPABASE_PROJECT_REF='<DEV_PROJECT_REF>'
export SUPABASE_ACCESS_TOKEN='<ACCESS_TOKEN>'
export SUPABASE_DB_PASSWORD='<DB_PASSWORD>'
npm run supabase:link
npm run supabase:push
npm run supabase:types
npm run verify
npm run dev:web
```

Mobilappen startas i en separat terminal:

```bash
npm run dev:mobile
```

## Säker leveransordning

```text
Cloud CI/Test → Staging → Production
```

`npm run cloud:verify` länkar mot det valda isolerade projektet, kör samtliga migrationer och startar databastestsviten. Använd aldrig produktionsprojektet som CI/Test-mål.

## Viktiga gates

- `npm run verify` måste vara grönt.
- Supabase Cloud CI/Test måste vara grönt från tom databas.
- Negativa RLS- och cross-tenant-tester måste vara gröna.
- 100 samtidiga acceptansförsök måste skapa exakt en vinnare.
- Staging måste klara webhook-, notifierings-, GPS-, POD- och ekonomiflödet.
- Databas- och Storage-återställning samt extern penetrationstestning måste dokumenteras före produktionsbeslut.
