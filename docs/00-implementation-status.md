# Trafexa – implementationsstatus

## Produktionsgrund som ingår

Den här leveransen etablerar en körbar monorepo-grund och implementerar de riskmässigt viktigaste delarna:

- gemensam kodbas för webb, mobil, domän och API;
- Supabase-scheman för tenant, fleet, transport, dispatch, tracking, dokument, ekonomi, integration, konfiguration och audit;
- RLS/RBAC med databasdrivna behörigheter;
- versionshanterad transport-state machine;
- versionslåsta workflows, dispatchpolicyer och prisavtal;
- deterministisk matchningsmotor med hårda krav före ranking;
- erbjudanden, kandidater, dispatchkörningar och exakt en aktiv tilldelning per transport;
- transaktionssäker `dispatch.accept_offer` med lås, idempotens och stabila felkoder;
- offlineprotokoll, lokal händelsekö och transaktionell status-RPC i mobilappen;
- transactional outbox, webhookmaterialisering, HMAC-signering, retry och dead-letter;
- privata Storage-buckets och dokumentversioner;
- kunddebitering och transportörsersättning som separata ekonomiska flöden;
- inloggning, tenant-onboarding, kontrollcenter och modulsidor för den operativa webbportalen;
- implementationsspecifikationer, VS Code tasks, GitHub CI och 16 automatiska kontraktstester.

## Kräver miljö eller leverantörskonfiguration

Följande kan inte göras produktionsklart utan externa konton, nycklar, avtal eller faktisk driftmiljö:

- Supabase-hosting, PITR och regional routing;
- Apple/Google appdistribution och pushcertifikat;
- SMS-, e-post- och pushleverantörer;
- Google Maps/HERE/Mapbox-adapter och kommersiella villkor;
- Fortnox, Visma, Business Central, SFTP och övriga kundspecifika adaptrar;
- virusskanningsmotor för Storage-objekt;
- SSO/MFA-policy hos vald identitetsleverantör;
- observability-konton, statusportal, penetrationstest och återställningsövning;
- kundspecifika workflow-, pris- och integrationsmappningar.

## Nästa leveransgräns

Första piloten bör aktivera en tenant, en region, en dispatchpolicy, 10–30 förare, en kartadapter, push, POD och en återrapporteringsadapter. Pilotdata ska avgöra rankingvikter och SLA-trösklar; dessa ska inte gissas globalt.

## Verifieringsnotering

Produktionsbuild, TypeScript och 16 kontraktstester är gröna. Samtliga tio SQL-migrationer har syntaxparsats. Den aktuella körmiljön saknar Docker/Postgres, så ett faktiskt `supabase db reset` återstår att köra lokalt innan databasen kopplas till staging.
