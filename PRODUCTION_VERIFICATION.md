# Trafexa – produktionshärdning och verifiering

Datum: 2026-07-21

## Beslut

Källkoden är ombyggd från prototypgrund till en produktionshärdad **stagingkandidat**. Alla punkter som kan implementeras och statiskt/lokalt verifieras utan externa miljöer har åtgärdats i repot. Slutligt produktions-GO kräver fortfarande de externa bevis som anges längst ned.

## Åtgärdsstatus för revisionsfynden

|   # | Fynd                                      | Åtgärd i koden                                                                                                      | Verifiering                             |
| --: | ----------------------------------------- | ------------------------------------------------------------------------------------------------------------------- | --------------------------------------- |
|   1 | Tenantadmin kunde nå plattformsroller     | Separata plattformsroller, rollscope och valideringstrigger                                                         | Kontraktstest + Cloud-negativtest ingår |
|   2 | Cross-tenant-referenser                   | Kompositunika nycklar och komposit-FK på tenantbundna relationer                                                    | SQL-/säkerhetskontroll + pgTAP          |
|   3 | För breda `SECURITY DEFINER`-rättigheter  | Schema- och funktionsrättigheter återkallade, explicit grant endast till betrodda anrop                             | Säkerhetskontroll + pgTAP               |
|   4 | Direkt DML kringgick affärsregler         | Kritiska mutationer flyttade till command-RPC:er med audit/outbox/idempotens                                        | Kontraktstest                           |
|   5 | För många PostgREST-scheman               | Endast `public` och `api` exponeras                                                                                 | Statisk säkerhetskontroll               |
|   6 | För bred Storage-åtkomst                  | Privata buckets, tenant-/assignmentbundna dokumentkommandon och signed upload                                       | SQL-/API-kontrakt; Cloud RLS-test krävs |
|   7 | Migration/RLS ej körverifierat            | pgTAP-svit och `cloud:verify` för separat Supabase Cloud CI/Test-projekt                                            | Kräver Cloud-credentials                |
|   8 | `accept_offer` återkvalificerade inte     | Återkontroll av tenant, kandidat, förare, fordon, pass, tillgänglighet, certifikat och konflikt i samma transaktion | Kontraktstest + 100-klienttestscript    |
|   9 | Workflow/dispatch saknade exekvering      | Versionslåst workflow, deterministisk qualification/ranking, vågor, timeout, eskalering och redispatch              | Domän-/databaskontrakt                  |
|  10 | OpenAPI och routes gled isär              | OpenAPI genereras från faktiska Next-routes och route-paritet är releasegate                                        | 51 paths / 59 operationer gröna         |
|  11 | API keys/scopes/rate limit saknades       | Principalresolver, hashade credentials, scopes, tenantbindning och rate limit i backend/databas                     | Route-/säkerhetskontroll                |
|  12 | Webhook SSRF/lease saknades               | DNS/IP-validering, HTTPS/port-policy, redirectblock, timeout, lease och begränsat svar                              | Kontraktstest                           |
|  13 | PGMQ/cron saknades                        | PGMQ-köer, cronjobb, claims, leases, retries och heartbeats                                                         | SQL-parser; Cloud-test krävs            |
|  14 | Webhookhemlighet låg inte i Vault         | Vault-secret-id används; rå hemlighet återlämnas endast vid skapande                                                | SQL-/worker-kontrakt                    |
|  15 | Mobilen använde hårdkodade UUID:n         | Riktig auth, workspace, offers, active assignment och API-data                                                      | Statisk säkerhetskontroll + TypeScript  |
|  16 | Offline nätverksfel blev permanent reject | Utökad state machine med retry/backoff/business reject/dead letter och monoton sekvens                              | Domäntest                               |
|  17 | Notification worker skickade inget        | Expo push samt generiska SMS-/e-postproviders med retry                                                             | Kod verifierad; skarpa providers krävs  |
|  18 | Webb visade demodata                      | Dashboard/moduler läser tenantbunden data genom serverlager/API                                                     | Build + TypeScript; stagingdata krävs   |
|  19 | POD/filskanning var ofullständigt         | Kamera, SHA-256, signed upload, finalize, karantän och malware-worker                                               | Kod verifierad; scanner/provider krävs  |
|  20 | Ekonomimotor saknades                     | Versionslåsta priser, serverberäkning, invoice basis, settlement och approval                                       | Kontraktstest; stagingfall krävs        |
|  21 | GPS-ingest saknade bindning/spoofskydd    | Assignment/device/session/sequence-bindning, monotoni och grundläggande hastighets-/spoofkontroller                 | TypeScript + kontrakt; fälttest krävs   |
|  22 | Backup/restore ej testat                  | Runbook och evidence-script för DB/PITR/Storage-restore                                                             | Kräver Supabase Cloud-övning            |
|  23 | ZIP innehöll `node_modules`               | Leverans-ZIP skapas source-only och kontrolleras före paketering                                                    | Manifest + storlekskontroll             |
|  24 | Observability/release gates saknades      | Request/correlation IDs, metrics, worker health, readiness, CI, audit, Cloud/backup/pen-test gates                  | Lokal CI grön; externa gates krävs      |

## Lokalt grönt

- Ren `npm ci --offline` från source-only-kopia.
- Prettier och ESLint.
- 21 av 21 automatiska tester.
- TypeScript i mobil, webb, API och domän.
- 17 SQL-filer passerar PostgreSQL-parser.
- OpenAPI: 51 paths och 59 operationer.
- Route-paritet: 59 av 59.
- Statiska produktionssäkerhetskontroller.
- Next.js 16.2.10 produktionsbuild, 36 genererade sidor.
- Expo SDK 55 dependency check mot lokal versionskarta.
- `npm audit --omit=dev`: 0 high, 0 critical, 11 moderate.

## Kvarvarande externa produktionsgates

Dessa kan inte fabriceras eller markeras gröna utan riktiga miljöer:

1. Kör samtliga migrationer från tomt Supabase Cloud CI/Test-projekt.
2. Kör pgTAP och negativa RLS-/cross-tenant-tester med riktiga Auth-användare.
3. Kör 100 samtidiga acceptanser och verifiera exakt en vinnare.
4. Testa push, SMS, e-post, malware scanner och kartprovider med skarpa stagingcredentials.
5. Kör EAS production builds och fysisk iOS-/Android-testning.
6. Utför PITR- och separat Storage-restore med sparat bevis.
7. Kör lasttest på order → dispatch → GPS → POD → ekonomiskt underlag.
8. Genomför oberoende penetrationstest och åtgärda eventuella fynd.
9. Kör avgränsad pilot och godkänn pilotens acceptanskriterier.

Slutligt GO ska endast ges när samtliga ovanstående bevis finns i `release-evidence/`.
