# Trafexa – implementationsstatus

## Levererad produktionshärdning

Den här leveransen ersätter prototypens osäkra genvägar med en gemensam, serverstyrd produktionsgrund:

- separerade plattforms- och tenantroller med skydd mot rolleskalering;
- kompositnycklar och tenantbundna databasrelationer;
- begränsade `SECURITY DEFINER`-funktioner och återkallad direkt-DML mot kritiska tabeller;
- PostgREST-exponering begränsad till `public` och `api`;
- principalbaserad autentisering för användare och API-nycklar, scopes och rate limits;
- versionslåsta workflows, dispatchpolicyer och prisavtal;
- deterministisk kvalificering, ranking, dispatchvågor, eskalering och redispatch;
- transaktionssäker acceptans med full återkvalificering och exakt en aktiv vinnare;
- riktig webbdata och versionerade API-rutter i stället för demodata och direkt tabellåtkomst;
- mobil inloggning, workspace, biometri, enhetsregistrering, push, GPS, POD och retrybar offlinekö;
- PGMQ, pg_cron, worker leases, worker heartbeats och readiness;
- Vault-baserade webhookhemligheter, HMAC, SSRF-skydd, retry, DLQ och replay;
- karantän, checksumma, MIME-/storleksvalidering och virusskanningsflöde för dokument;
- serverberäknade fakturaunderlag och transportörsavräkningar med godkännandesteg;
- onboarding, import/export, ruttberäkning, realtime-auktorisering och integrationshälsa;
- OpenAPI 3.1 genererad från faktiska routes samt automatisk route-paritetskontroll;
- Cloud-testverktyg för tenantisolering, 100 samtidiga acceptanser och backup/restore-evidence.

## Lokalt verifierat 2026-07-21

```text
npm ci --offline                  GODKÄND från ren källkopia
Prettier                         GODKÄND
ESLint                           GODKÄND
Node-kontraktstester             21/21 GODKÄNDA
TypeScript                       GODKÄND i fyra workspaces
PostgreSQL syntaxparse           17/17 SQL-filer GODKÄNDA
OpenAPI                          51 paths / 59 operationer GODKÄNDA
Route-paritet                    59/59 operationer GODKÄNDA
Statiska säkerhetskontroller     GODKÄNDA
Next.js production build        GODKÄND från ren installation
Expo dependency check           GODKÄND mot lokal SDK 55-karta
npm audit --omit=dev             0 high, 0 critical, 11 moderate
```

Expo Doctor passerade 17 av 19 kontroller. De två återstående kontrollerna kräver internetåtkomst till Expos API och React Native Directory och kunde därför inte köras färdigt i den nätverksbegränsade byggmiljön.

## Obligatoriska externa releasegates

Koden är en produktionshärdad stagingkandidat, inte ett automatiskt produktions-GO. Följande kräver riktiga miljöer, credentials och dokumenterade bevis:

- migration från tomt Supabase Cloud CI/Test-projekt;
- pgTAP-, RLS- och cross-tenant-tester mot riktig Postgres;
- 100 samtidiga acceptanser mot staging med exakt en vinnare;
- webhook-, push-, SMS-, e-post-, malware- och kartprovider i staging;
- EAS production builds och test på fysiska iOS-/Android-enheter;
- verifierad PITR- och separat Storage-återställning;
- lasttest, extern penetrationstestning och pilotgodkännande.

Dessa gates finns som scripts och runbooks i repot men kan inte sanningsenligt markeras gröna utan de externa miljöerna.
