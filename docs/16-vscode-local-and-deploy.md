# VS Code, lokal drift och Supabase-synk

## Ny lokal installation

```bash
unzip trafexa-production-foundation.zip
cd trafexa
code .
cp .env.example .env.local
npm ci
npm run supabase:start
npm run supabase:reset
npm run supabase:types
npm run verify
```

Hämta lokala Supabase-nycklar med `npx supabase status` och lägg dem i `.env.local` innan webb och mobil startas.

```bash
npm run dev:web
```

Öppna en andra terminal:

```bash
npm run dev:mobile
```

## Synka till ett befintligt lokalt projekt

Kör från katalogen där zip-filen packats upp. Byt sökvägen till din egen projektmapp.

```bash
rsync -av --delete \
  --exclude node_modules \
  --exclude .next \
  --exclude .expo \
  --exclude dist \
  --exclude .env.local \
  ./trafexa/ /ABSOLUT/SÖKVÄG/TILL/trafexa/
```

`--delete` ska bara användas när målkatalogen är avsedd att vara en ren kopia av denna leverans.

## Första Git-repot

```bash
git init
git add .
git commit -m "feat: initialize Trafexa transport platform"
```

## Länka och synka hostad Supabase

```bash
npx supabase login
npx supabase link --project-ref YOUR_PROJECT_REF
npx supabase db push
npx supabase secrets set \
  TRAFEXA_WORKER_TOKEN="replace-with-strong-random-token" \
  TRAFEXA_WEBHOOK_ENCRYPTION_KEY="replace-with-32-byte-secret"
npx supabase functions deploy webhook-worker --no-verify-jwt
npx supabase functions deploy notification-worker --no-verify-jwt
```

Verifiera migrationshistoriken efter push:

```bash
npx supabase migration list
```

## Produktionskontroll

```bash
npm ci
npm run verify
```

Databasen måste verifieras i ett separat Supabase Cloud CI/Test-projekt med `npm run cloud:verify`. En grön TypeScript-build ersätter inte ett faktiskt migration-, pgTAP- och RLS-test mot riktig Postgres.
