# Databasmodell och migrationsspecifikation

## Principer

Alla tekniska tidsstämplar lagras som `timestamptz` i UTC. Lokal tidszon sparas på organisation, plats, depå och förare. Pengar lagras som heltal i minor units plus ISO 4217-valuta. Tenantägda rader har `organization_id` och sammansatta foreign keys används där det förhindrar cross-tenant-referenser.

## Scheman

- `app`: organisationer, medlemmar, kunder, platser, transportorder, stopp, status och notifieringar.
- `fleet`: åkerier, förare, fordon, släp, tillgänglighet, skift och certifikat.
- `configuration`: workflowdefinitioner, publicerade versioner, dispatchpolicyer, moduler och branschpaket.
- `dispatch`: körningar, kandidater, erbjudanden, mottagare, tilldelningar och eskaleringar.
- `tracking`: GPS-punkter, offlinehändelser, geofences, ETA och ruttsnapshots.
- `documents`: dokumentposter, versioner, POD och incidenter.
- `billing`: prisavtal, prisversioner, charge lines, fakturaunderlag, avräkningar, tvister och justeringar.
- `integration`: API-nycklar, idempotens, domain events, webhooks, adapters samt import/export.
- `audit`: append-only auditlogg.

## Migrationsregler

1. Migrationer är framåtriktade och immutabla efter att de körts i delad miljö.
2. Datakonverteringar delas från DDL när låsrisken är hög.
3. Säkerhetsfunktioner använder explicit `search_path`.
4. Kritiska RPC:er är `SECURITY DEFINER`, men gör alltid egen auth-, tenant- och permissionkontroll.
5. Ny tenanttabell får inte mergas utan RLS-policy och cross-tenant-test.
6. Versionslåsta referenser får inte uppdateras på redan startade transporter.
7. Destruktiva ändringar genomförs expand → backfill → switch → contract.
