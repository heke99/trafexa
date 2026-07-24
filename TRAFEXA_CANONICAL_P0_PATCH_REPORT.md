# Trafexa – canonical P0-patch och verifieringsrapport

**Datum:** 2026-07-24  
**Omfattning:** Statisk källkodsgranskning och konkret P0-korrigeringspaket mot den bifogade canonical målbilden.

## 1. Samlad bedömning

Den uppladdade projektversionen hade en omfattande arkitekturgrund men kunde inte godkännas som canonical eller produktionsklar. De viktigaste runtimekedjorna hade fortfarande kontraktsfel trots gröna befintliga tester.

Den här patchen reparerar en **minimal canonical P0-ryggrad** för:

- auth-callback och redirectskydd;
- signup/resetflöde;
- serverhärledd onboardingstatus;
- tenant lifecycle i principal-gaten;
- transportvalidering, confirm, ready och completion;
- dispatchstart;
- offeracceptans och resurslåsning;
- stop-aware assignment events;
- strikt offlineordning;
- GPS-buffer med retry;
- dokument/POD med pending scan;
- assignment completion;
- asynkront ekonomitrigger;
- typed critical RPC-kontrakt;
- OpenAPI-routeparitet;
- pgTAP-kontrakttester.

Patchen är **inte ett påstående om att hela målbilden är färdig eller produktionsklar**. De blockerande runtimeverifieringarna i avsnitt 8 måste fortfarande genomföras.

---

## 2. Grundfel som fanns i uppladdad version

### 2.1 Dispatchstart hade fel kontrakt

API-fasaden anropade dispatchmotorn utan hela det canonical kontraktet. Bland annat saknades payload hash och komplett principal-/requestkontext. Det gjorde idempotens och auditkedjan ofullständig.

### 2.2 Offeracceptans var inte tillräckligt resurslåst

Erbjudandet och transporten kunde låsas, men den faktiska förar–fordonskombinationen var inte en canonical resurs. Kandidater skapades genom kombinationer i stället för verkliga operativa bindningar. Parallella transporter kunde därför konkurrera om samma förare eller fordon.

### 2.3 Assignment-event hade semantiskt fel parameterordning

Klienten och SQL-funktionen använde olika betydelse för parametrarna. Event-ID, eventtyp och device-ID kunde hamna i fel fält. Klienten skickade dessutom en egen önskad status i stället för ett domänevent som servern härleder status från.

### 2.4 Transportflödet saknade exponerad canonical ryggrad

Order kunde skapas som draft, men validate, confirm, ready-for-dispatch och komplett completionkedja saknades eller var inte exponerade konsekvent genom API och RPC.

### 2.5 Onboarding kunde självdeklareras genom JSON

Efter företagssteget användes ett generiskt JSON-fält. Ett steg kunde markeras klart utan att motsvarande canonical resurser faktiskt existerade.

### 2.6 Aktivering och readiness litade för mycket på markerade steg

Readiness kontrollerade inte tillräckligt att riktiga kunder, resurser, publicerade policyversioner och worker heartbeats fanns.

### 2.7 Signup och Supabase-konfiguration motsade varandra

UI erbjöd registrering samtidigt som signup var avstängt i Supabase-konfigurationen.

### 2.8 Auth-callback kunde acceptera osäkra redirectvärden

Callbacken behövde blockera externa, protokollrelativa, backslash- och kodade redirectvarianter samt hantera fel från session exchange.

### 2.9 POD-flödet hade en skanningsrace

Mobilen finaliserade dokumentet och skickade omedelbart POD, medan servern krävde att dokumentet redan var clean. Malware-skanning är asynkron och kunde därför blockera normala leveranser.

### 2.10 Completion och ekonomi var felkopplade

Ekonomiberäkning kunde triggas direkt i samma transaktion som completion. Ett fel i ekonomimotorn kunde rulla tillbaka den operativa completionen. Completion behövde i stället publicera ett durable queue-jobb.

### 2.11 GPS-fel tappades tyst

Bakgrundspositioner skickades best effort och försvann vid nätverksfel. Det saknades lokal kö och kontrollerad retry.

### 2.12 Tester verifierade huvudsakligen textmönster

De befintliga testerna passerade trots brutna SQL-signaturer eftersom de i stor utsträckning kontrollerade att vissa ord eller filer existerade.

---

## 3. Implementerade korrigeringar

### 3.1 Ny framåtriktad P0-migration

Ny migration:

```text
supabase/migrations/20260724000100_canonical_p0_runtime_fixes.sql
```

Migrationen:

- lägger explicit `step_order` på onboardingsteg;
- skapar readiness evidence;
- gör tracking events stop-aware;
- inför POD-verifieringsstatus;
- skapar `fleet.driver_vehicle_shifts`;
- validerar carrierlinjen mellan förare, fordon, släp och bindning;
- serialiserar alla aktiva assignmentvägar på förare och fordon;
- reparerar dispatchmotorns candidate generation;
- reparerar dispatchstartens fulla signatur;
- härdar offeracceptans med bindningslås och slutlig resurskontroll;
- inför serverstyrda assignment events;
- kräver strikt sekvens `senaste + 1`;
- inför validate, confirm och ready-kommandon;
- inför complete-assignment och complete-transport;
- gör POD `pending_scan` tills alla evidensdokument är clean;
- tar med signaturdokument i ownership- och scanvalidering;
- avvisar infected/quarantined dokument;
- låter dokumentworkern verifiera POD och slutföra assignment;
- stänger tracking sessions;
- frigör förarens availability;
- köar `billing_calculations` efter completion;
- förstärker readiness;
- gör onboarding completion serverhärledd;
- förstärker typed realtime topics;
- återkallar direkt exekvering för klientroller.

### 3.2 Nya canonical API-endpoints

Följande endpoints har lagts till:

```text
POST /api/v1/transport-orders/{id}/validate
POST /api/v1/transport-orders/{id}/confirm
POST /api/v1/transport-orders/{id}/ready-for-dispatch
POST /api/v1/transport-orders/{id}/complete
POST /api/v1/assignments/{id}/complete
```

Dispatch-, acceptans- och assignment-event-rutter skickar nu kompletta namngivna argument.

### 3.3 Typed critical RPC-kontrakt

Ny fil:

```text
packages/api/src/rpc-contracts.ts
```

Den binder kritiska RPC-namn till deras argument och returtyper. `criticalApiRpc` förhindrar att kritiska anrop byggs som fria, otypade argumentobjekt.

Detta ersätter inte en full genererad `database.types.ts`. Den måste fortfarande genereras från en migrerad databas.

### 3.4 Säker auth och signup

Implementerat:

- intern redirectallowlist;
- blockering av `//`, backslash, protokoll och kodade bypasser;
- kontroll av `exchangeCodeForSession`-fel;
- signup som överensstämmer med Supabase-konfigurationen;
- glömt lösenord;
- reset password-sida;
- terms/privacy metadata vid signup.

Captcha och distribuerad rate limiting är inte färdigimplementerade i denna patch.

### 3.5 Riktig onboardingverifiering

Den generiska JSON-textarean är borttagen. UI använder strukturerade fält och servern avgör om varje steg är complete eller blocked genom att kontrollera canonical data.

Exempel:

- publicerad workflowversion;
- publicerad dispatchpolicy;
- aktiv API credential eller webhook;
- aktiv notification template;
- aktiv driver–vehicle-bindning;
- slutfört syntetiskt transporttest med verifierad POD.

Patchen innehåller kontrollen av activation evidence, men inte en full automatisk runner som skapar och genomför hela syntetiska testtransporten.

### 3.6 Mobilflöde och offlineordning

Implementerat:

- stop-ID i alla operativa events;
- serverhärledd status;
- expected assignment version;
- monoton sekvens;
- synkning strikt per assignment;
- stopp efter första conflict/retry;
- rebase av efterföljande event;
- full pickup/delivery progression;
- normaliserad API-origin utan `/api/v1/api/v1`;
- timeout och AbortController;
- request-, correlation- och deviceheaders;
- korrekt 204-hantering.

### 3.7 GPS-buffer

Positioner:

1. får sequence number;
2. sparas lokalt;
3. skickas i ordning;
4. tas bort först efter accepterat API-anrop;
5. ligger kvar vid nätverksfel;
6. försöks om vid aktivt uppdrag.

Kön använder fortfarande AsyncStorage och är inte en krypterad SQLite-databas. Krypterad evidenslagring återstår.

### 3.8 Dokument och POD

POD kräver minst ett evidensdokument. Servern kontrollerar både `documentIds` och `signatureDocumentId`.

Svarskod:

- `201` när evidensen redan är verifierad;
- `202` när POD väntar på skanning.

Dokumentworkern:

- sätter clean, infected eller failed;
- avvisar POD vid malware;
- behåller pending status vid scannerfel;
- verifierar POD när samtliga dokument är clean;
- försöker slutföra assignment när stopp och evidens är klara.

### 3.9 Ekonomiskt trigger

Assignment completion kör inte längre ekonomiberäkningen inline. Den skickar ett meddelande till:

```text
billing_calculations
```

Det separerar operativ completion från ekonomi och förhindrar att ett ekonomifel rullar tillbaka en levererad transport.

Själva billing-workerns fulla idempotens och orphan-säkerhet måste verifieras och vid behov härdas i nästa fas.

### 3.10 OpenAPI

OpenAPI är uppdaterad till version `1.2.0` och har parity med aktuell routeyta:

- 56 paths;
- 64 operationer;
- stabilare felkoder;
- alla operationer har operationId och 500-response.

Schemas är fortfarande generiska på flera endpoints. Full request-/responsemodellering återstår.

---

## 4. Tester som lagts till

### Node-kontrakttester

Ny fil:

```text
tests/canonical-runtime-contract.test.mjs
```

Tester täcker bland annat:

- open redirect-varianter;
- dubbel API-prefix;
- kompletta RPC-signaturer;
- stop-aware assignment events;
- aktiv driver–vehicle-bindning;
- resurslåsning vid acceptans;
- assignment resource guard;
- serverhärledd onboarding;
- pending scan;
- signaturdokument;
- strikt eventsekvens;
- asynkront billingtrigger;
- lokal GPS-kö.

### pgTAP-kontrakttest

Ny fil:

```text
supabase/tests/003_canonical_p0_runtime.test.sql
```

Testet verifierar mot en riktig databas att:

- rätt RPC-signaturer finns;
- bindingtabell och triggers finns;
- tracking events har stop-ID;
- POD har verification lifecycle;
- billingkön finns;
- dispatchmotorn använder bindings;
- eventsekvensen är strikt;
- API-kommandon inte kan köras direkt av authenticated.

pgTAP-filen har skapats men kunde inte köras i granskningsmiljön.

---

## 5. Verifieringsresultat i granskningsmiljön

### Godkänt

```text
npm test
33 tester
33 godkända
0 misslyckade
```

```text
OpenAPI parity
56 paths
64 operationer
0 saknade
0 stale
```

```text
Production security static checks passed
```

```text
TypeScript parser/syntax
126 TS/TSX-filer parsade utan syntaxfel
```

### Kunde inte verifieras fullständigt

`npm run typecheck` kunde inte slutföras eftersom projektets npm-beroenden inte fanns installerade och paket inte kunde hämtas i miljön. Felen dominerades av saknade moduler och typer som React, Next.js, Expo, Zod och Supabase.

`npm run sql:check` kunde inte starta eftersom `libpg-query` saknades.

Följande har därför **inte** verifierats här:

- `npm ci` från tom miljö;
- full TypeScript-check;
- Next.js production build;
- Expo-check;
- lokal Supabase-start;
- migration reset från tom databas;
- uppgradering från tidigare schema;
- pgTAP;
- genererad `database.types.ts`;
- verkliga API-integrationstester;
- 100 samtidiga acceptansförsök;
- tenantisolation mot PostgreSQL/RLS/Realtime/Storage;
- full E2E;
- backup restore.

---

## 6. Kvarvarande produktionsblockerare

Patchen får inte betraktas som full målbild. Följande återstår:

1. Kör migrationen mot en tom lokal Supabase och en kopia av tidigare schema.
2. Generera och checka in komplett `packages/api/src/database.types.ts`.
3. Kör pgTAP och korrigera alla SQL-runtimefel.
4. Installera beroenden och kör full typecheck/build.
5. Kör 100 samtidiga offeracceptanser mot riktig PostgreSQL.
6. Kör negativa tenanttester för HTTP, RPC, RLS, Realtime och Storage.
7. Implementera automatisk syntetisk activation-test-runner.
8. Bygg riktiga onboardingformulär för kunder, användare, fleet, workflow, policy och integrationer; nu verifieras flera steg men skapas inte komplett i wizardflödet.
9. Implementera full CRUD i dashboardmodulerna. Statiska/falska actionknappar har neutraliserats, men modulerna är inte kompletta produkter.
10. Implementera och verifiera samtliga workers för route, ETA, billing, import, export och audit.
11. Härda billing worker för full idempotens och förbud mot orphan invoice/settlement records.
12. Flytta mobilens evidens- och GPS-kö till krypterad lokal databas.
13. Implementera offline POD draft, resumable upload, signaturcapture, barcode och quarantine-UX.
14. Inför den fulla organisation lifecycle-modellen om `provisioning` och `trial_ready` ska vara egna statusar.
15. Utöka RBAC till de mer granulara permissions som målbilden kräver.
16. Lägg fulla OpenAPI request-/responseschemas och runtimevalidering.
17. Implementera captcha och distribuerad rate limiting för authflöden.
18. Verifiera worker heartbeats per obligatorisk workertyp, inte endast att någon heartbeat finns.
19. Verifiera webhook challenge, DNS rebinding, secret rotation och delivery evidence end-to-end.
20. Slutför full webbprodukt innan någon sida markeras som live.

---

## 7. Rekommenderad byggordning efter patchen

### Gate 1 – Databas och kontrakt

1. Installera Docker och Supabase CLI.
2. Kör lokal reset.
3. Kör pgTAP.
4. Korrigera SQL-runtimefel.
5. Generera databastyper.
6. Kör typecheck och build.

### Gate 2 – Canonical E2E

Bygg ett test som kör:

```text
signup
→ verify
→ onboarding
→ activation evidence
→ create transport
→ validate
→ confirm
→ ready
→ dispatch
→ accept
→ execute all stops
→ upload POD
→ scan clean
→ complete assignment
→ complete transport
→ billing job queued
→ audit/outbox verified
```

### Gate 3 – Concurrency och isolation

- 100 parallella acceptanser;
- samma förare mot två transporter;
- samma fordon mot två transporter;
- två tenants genom alla accessvägar;
- suspended tenant genom user och API key.

### Gate 4 – Produktflöden

Först därefter byggs fulla webbmoduler, automatiskt onboardingtest, avancerad dispatch, ekonomi och BI.

---

## 8. Exakta lokala verifieringskommandon

```bash
cd /absolute/path/to/trafexa
npm run verify:p0
```

Scriptet kör:

- `npm ci`;
- kontrakttester;
- lokal Supabase;
- full migration reset;
- pgTAP;
- databastyper;
- typecheck;
- SQL/OpenAPI/route/security checks;
- build;
- Expo-check.

Manuellt:

```bash
cd /absolute/path/to/trafexa
npm ci
npm run supabase:start
npm run supabase:reset
npm run supabase:test
npm run supabase:types:local
npm run typecheck
npm run sql:check
npm run openapi:check
npm run routes:check
npm run security:check
npm run build
npm run expo:check
```

Stoppa lokal Supabase:

```bash
npm run supabase:stop
```

---

## 9. Produktion – applicera först efter godkänd lokal gate

```bash
cd /absolute/path/to/trafexa
npm ci
npx supabase login
npx supabase link --project-ref "$SUPABASE_PROJECT_REF"
npx supabase db push --linked --include-all
npx supabase gen types typescript --linked > packages/api/src/database.types.ts
npm run typecheck
npm run build
```

Kör inte `db push` innan lokal reset, pgTAP och E2E är gröna.

---

## 10. Applicera patcharkivet med rsync

```bash
export TRAFEXA_PATH="/absolute/path/to/trafexa"
cd ~/Downloads
unzip -q trafexa-canonical-p0-patch-only.zip -d trafexa-canonical-p0-patch-only
rsync -av \
  --exclude '.git/' \
  --exclude '.env' \
  --exclude '.env.local' \
  trafexa-canonical-p0-patch-only/ "$TRAFEXA_PATH/"
```

Kontrollera därefter diffen innan migration eller deploy:

```bash
cd "$TRAFEXA_PATH"
git status --short
git diff --stat
npm run verify:p0
```

---

## 11. Slutsats

Den uppladdade versionen var inte canonical trots gröna statiska tester. Patchen korrigerar de mest kritiska kontrakts-, state-, concurrency-, onboarding-, POD- och offlinebristerna och gör nästa verifieringssteg konkret.

**Produktionsgodkännande är fortfarande blockerat** tills migration reset, pgTAP, genererade databastyper, build, E2E, concurrency och tenantisolation har passerat i en riktig Supabase/PostgreSQL-miljö.
