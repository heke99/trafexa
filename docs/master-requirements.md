# Masterkravspecifikation

## Global transport-, dispatch- och transportorkestreringsplattform

---

# 1. Produktens övergripande mål

Systemet ska vara en global, multi-tenant och API-first plattform som automatiserar hela transportkedjan:

```text
Transportorder
→ validering
→ workflow
→ kvalificering av resurser
→ matchning
→ erbjudande eller direkt tilldelning
→ acceptans
→ genomförande
→ GPS och statusuppföljning
→ leveransbevis
→ ekonomiskt underlag
→ återrapportering till kundens system
```

Plattformen ska koppla samman:

- transportköpare,
- transportledning,
- egna förare,
- externa åkerier,
- underleverantörer,
- slutkunder,
- lager och terminaler,
- ERP-system,
- TMS,
- WMS,
- ekonomisystem,
- telematiksystem,
- kart- och ruttjänster.

Systemet ska byggas som ett integrations- och automationslager ovanpå kundens befintliga system. Kunden ska inte behöva byta ERP, TMS eller WMS för att använda plattformen.

Den centrala produktdefinitionen är:

> En global transportorkestreringsplattform som kopplar ihop befintliga affärssystem med förare, fordon och transportörer och automatiserar hela flödet från order och dispatch till leveransbevis, fakturaunderlag och återrapportering.

---

# 2. Marknadspositionering

Produkten ska inte primärt marknadsföras som:

- ännu ett traditionellt TMS,
- ett kartverktyg,
- en enkel förarapp,
- ett generiskt AI-system,
- enbart ett bokningssystem.

Den ska positioneras som:

> Realtidsdispatch och transportautomation utan att kunden behöver byta sina befintliga system.

Alternativ formulering:

> Vi kopplar ihop era ERP-, TMS- och WMS-system med förare, fordon och transportörer och automatiserar allt från transportorder till leveransbevis och ekonomisk återrapportering.

De viktigaste kommersiella fördelarna är:

- färre manuella beslut,
- färre telefonsamtal,
- mindre dubbelregistrering,
- snabbare tilldelning,
- färre fel,
- högre kapacitetsutnyttjande,
- mindre tomkörning,
- bättre kundinformation,
- snabbare fakturering,
- full spårbarhet.

---

# 3. Primära kundgrupper

## 3.1 Transport- och logistikföretag

- bud- och expressbolag,
- åkerier,
- regional distribution,
- last-mile,
- kyl- och frystransporter,
- maskintransporter,
- bygg- och materialtransporter,
- avfall och återvinning,
- reservdelslogistik,
- bärgning och vägassistans.

## 3.2 Transportköpare

- grossister,
- byggföretag,
- industri,
- e-handel,
- kommunala bolag,
- lager,
- terminaler,
- 3PL-företag,
- fastighets- och servicekoncerner.

## 3.3 Offentliga och entreprenadbaserade verksamheter

- kommunala transportuppdrag,
- snöröjning,
- avfallshantering,
- vägunderhåll,
- serviceentreprenader,
- beredskapsuppdrag.

## 3.4 Programvaruföretag

Andra programvaruleverantörer ska kunna använda:

- transport-API,
- dispatch-API,
- white-label webbportal,
- white-label mobilapp,
- webhookmotor,
- inbyggd transportorkestrering.

---

# 4. Grundläggande arkitekturprincip

Systemet ska byggas som:

> En gemensam stabil kärna, konfigurerbara workflows, aktiverbara moduler, branschpaket och separata integrationsadaptrar.

Det ska finnas:

- en gemensam kodbas,
- en gemensam domänmodell,
- ett gemensamt API,
- samma webbapplikation,
- samma mobilapp,
- samma säkerhetsmodell,
- samma auditmodell.

Skillnader mellan kunder ska styras av:

- företagskonfiguration,
- aktiverade moduler,
- workflows,
- dispatchregler,
- matchningsregler,
- statusmallar,
- formulärmallar,
- dokumentkrav,
- behörigheter,
- språk,
- integrationer,
- notifieringsmallar,
- branschpaket.

Det ska inte byggas separata kodbaser för exempelvis Bring, byggföretag, kommuner eller 3PL.

## 4.1 Det som får vara konfigurerbart

- acceptanstid,
- dispatchstrategi,
- geografisk radie,
- poängvikter,
- kvalificeringsregler,
- eskaleringsregler,
- statusflöden,
- obligatoriska dokument,
- notifieringar,
- formulär,
- prisregler,
- godkännandeflöden,
- integrationsinställningar.

## 4.2 Det som aldrig får vara fritt konfigurerbart

- tenantisolering,
- RLS,
- transaktionssäker acceptans,
- databasconstraints,
- idempotens,
- auditlogg,
- säkerhetskontroller,
- webhooksignering,
- ekonomisk versionshantering,
- grundläggande dataintegritet.

---

# 5. Systemets gränssnitt

Systemet ska bestå av en webbapplikation och en mobilapplikation som använder samma backend och samma affärslogik.

## 5.1 Webbapplikation

Webbapplikationen ska byggas med Next.js och React.

Den ska innehålla följande portaler.

### Transportledningsportal

Transportledningen ska kunna:

- se alla transporter på karta och i lista,
- se nya, erbjudna, accepterade och aktiva uppdrag,
- se förseningar och avvikelser,
- skapa och redigera transportorder,
- starta och stoppa dispatch,
- direktilldela transporter,
- omfördela transporter,
- se vilka som fått erbjudanden,
- se varför kandidater kvalificerades eller exkluderades,
- följa förare och fordon,
- kommunicera med förare och åkerier,
- hantera dokument och leveransbevis,
- skapa och granska fakturaunderlag,
- se KPI:er och rapporter.

### Företagsadministration

Företagsadministratören ska kunna hantera:

- företagsuppgifter,
- språk och region,
- användare,
- roller,
- depåer,
- verksamhetsområden,
- förare,
- fordon,
- släp,
- certifikat,
- dispatchregler,
- workflows,
- transporttyper,
- dokumentkrav,
- notifieringsmallar,
- prisavtal,
- integrationer,
- API-nycklar,
- webhooks,
- abonnemang.

### Kundportal

Transportkunden ska kunna:

- boka transport,
- använda bokningsmallar,
- importera flera transporter,
- följa transporter,
- se ETA,
- se karta,
- se status och historik,
- kommunicera med transportledning,
- hämta leveransbevis,
- hantera dokument,
- se fakturor och fakturaunderlag,
- hantera API och webhooks.

### Åkeriportal

Externa åkerier ska kunna:

- hantera företagsuppgifter,
- administrera förare,
- administrera fordon och släp,
- registrera tillgänglighet,
- hantera certifikat,
- ta emot transporterbjudanden,
- acceptera eller avvisa,
- tilldela accepterat uppdrag till egen förare,
- följa transporter,
- ladda upp dokument,
- se avräkning,
- se SLA och prestation.

### Plattformsadministration

Plattformsägaren ska kunna hantera:

- alla tenants,
- abonnemang,
- användning,
- feature flags,
- systemstatus,
- integrationer,
- säkerhetsincidenter,
- supportåtkomst,
- datalagringsregioner,
- språkpaket,
- systemkonfiguration,
- drift och köer.

---

# 6. Mobilapplikation

Mobilappen ska byggas i React Native/Expo för iOS och Android.

En PWA kan finnas som reserv, men får inte vara den primära förarlösningen.

Mobilappen ska innehålla:

- säker inloggning,
- biometrisk upplåsning,
- företags- och arbetsyteval,
- arbetspass,
- tillgänglig eller ej tillgänglig,
- uppdragserbjudanden,
- nedräkning,
- acceptera eller avvisa,
- avvisningsorsaker,
- kommande uppdrag,
- dagens rutt,
- navigation,
- transportinstruktioner,
- kontaktuppgifter,
- dokument,
- GPS-spårning,
- geofencing,
- statusuppdateringar,
- intern chatt,
- kamera,
- fotodokumentation,
- streckkod och QR-kod,
- signatur,
- leveransbevis,
- skade- och avvikelserapportering,
- transporthistorik,
- offlinehantering.

## 6.1 Pushnotiser

Mobilappen ska få notiser för:

- nytt uppdrag,
- erbjudande som snart löper ut,
- accepterat uppdrag,
- ändrat uppdrag,
- avbrutet uppdrag,
- nytt meddelande,
- ruttändring,
- försening,
- saknat leveransbevis,
- certifikat som löper ut,
- eskalering.

Pushnotisen får aldrig vara den slutliga sanningskällan. Appen ska alltid hämta aktuellt tillstånd från API:t innan en kritisk åtgärd.

## 6.2 Offlinefunktion

Appen ska lokalt lagra:

- aktiva uppdrag,
- stopp,
- adresser,
- instruktioner,
- dokument,
- ännu inte synkroniserade statusar,
- GPS-händelser,
- foton,
- signaturer.

Varje offlinehändelse ska innehålla:

```text
client_event_id
device_id
transport_order_id
sequence_number
occurred_at_device
received_at_server
payload_version
sync_status
```

Servern avgör om händelsen fortfarande är giltig när den synkroniseras.

---

# 7. Global språk- och regionhantering

Vid onboarding ska företaget välja:

- standardspråk,
- land,
- tidszon,
- valuta,
- datumformat,
- tidformat,
- 12- eller 24-timmarsformat,
- veckans första dag,
- måttenhetssystem,
- viktmått,
- avståndsmått,
- temperaturmått,
- telefonlandsnummer.

Första versionen ska minst stödja:

```text
sv-SE
en-GB
```

## 7.1 Företagets språk

Företagets valda språk ska som standard styra:

- webbapplikationen,
- mobilappen,
- användarinbjudningar,
- e-post,
- SMS,
- pushnotiser,
- dokumentmallar,
- rapporter,
- kundportal,
- åkeriportal,
- systemmeddelanden,
- statusvisning.

Företaget ska kunna välja:

- tvinga samma språk för alla användare,
- tillåta individuella språkval.

Prioritetsordningen ska vara:

```text
användarens språk
→ kundens kommunikationsspråk
→ mottagarens kommunikationsspråk
→ företagets standardspråk
→ plattformens reservspråk
```

## 7.2 Språkneutral data

Statusar och affärskoder ska alltid sparas språkneutralt:

```text
assigned
accepted
en_route_to_pickup
arrived_at_pickup
loaded
en_route_to_delivery
delivered
cancelled
```

Gränssnittet översätter sedan koderna till rätt språk.

Fritext ska:

- sparas i originalspråk,
- märkas med språk,
- kunna maskinöversättas,
- alltid behålla originaltexten,
- markeras när texten är automatiskt översatt.

Kritiska säkerhetsinstruktioner ska även representeras genom standardiserade koder.

---

# 8. Företags-onboarding

Onboarding ska vara stegvis.

## Steg 1: Företag

- juridiskt namn,
- handelsnamn,
- registreringsnummer,
- skattenummer,
- adress,
- faktureringsuppgifter,
- land.

## Steg 2: Språk och region

- standardspråk,
- tidszon,
- valuta,
- måttenheter,
- datumformat,
- tidformat.

## Steg 3: Verksamhet

- transporttyper,
- egna förare,
- externa transportörer,
- fordon,
- depåer,
- verksamhetsområden,
- öppettider.

## Steg 4: Arbetsflöden

- transportstatusar,
- obligatoriska steg,
- signaturkrav,
- fotokrav,
- dokumentkrav,
- avvikelseflöden.

## Steg 5: Dispatch

- direkt tilldelning,
- broadcast,
- sekventiell dispatch,
- dispatch i vågor,
- acceptanstid,
- geografisk radie,
- poängvikter,
- eskalering.

## Steg 6: Integrationer

- ERP,
- TMS,
- WMS,
- ekonomisystem,
- telematik,
- REST API,
- webhooks,
- SFTP,
- filimport.

## Steg 7: Kommunikation

- e-postavsändare,
- SMS-avsändare,
- push,
- mallar,
- reservkanaler,
- språk.

## Steg 8: Personal och resurser

- användare,
- förare,
- fordon,
- släp,
- roller,
- certifikat.

## Steg 9: Test och aktivering

- skapa testtransport,
- skicka testerbjudande,
- acceptera via mobilapp,
- genomföra statusflöde,
- skapa leveransbevis,
- verifiera webhook,
- verifiera integration,
- aktivera produktion.

---

# 9. Gemensam transportkärna

Alla kundtyper ska använda samma grundmodell.

Kärnan ska innehålla:

- organisation,
- kund,
- order,
- transport,
- sändning,
- stopp,
- plats,
- tidsfönster,
- förare,
- fordon,
- släp,
- transportör,
- kapacitet,
- krav,
- erbjudande,
- tilldelning,
- status,
- dokument,
- leveransbevis,
- pris,
- händelser.

Branschspecifika krav ska läggas ovanpå kärnan.

Exempel:

### Kranbil

- lyftkapacitet,
- räckvidd,
- stödben,
- etableringsyta.

### Kyltransport

- temperaturintervall,
- temperaturgivare,
- kylklass.

### ADR

- UN-nummer,
- faroklass,
- förarbehörighet,
- fordonsgodkännande.

### Snöröjning

- arbetsområde,
- plogtyp,
- saltkapacitet,
- inställelsetid.

---

# 10. Transportens huvudflöde

Standardflödet ska vara:

```text
draft
→ confirmed
→ ready_for_dispatch
→ dispatching
→ assigned
→ accepted
→ en_route_to_pickup
→ arrived_at_pickup
→ loading
→ loaded
→ en_route_to_delivery
→ arrived_at_delivery
→ unloading
→ delivered
→ proof_of_delivery_submitted
→ completed
```

Alternativa slutstatusar:

```text
cancelled
failed
delivery_failed
returned
partially_completed
```

Varje statusövergång ska definiera:

- vem som får utföra den,
- vilka krav som måste vara uppfyllda,
- vilken auditlogg som skapas,
- vilka webhooks som skickas,
- vilka notifieringar som skapas,
- om ekonomiskt underlag påverkas,
- om övergången kan korrigeras.

Felaktiga statusar ska inte skrivas över. En korrigeringshändelse ska skapas.

---

# 11. Workflowmotorn

Workflowmotorn ska vara versionshanterad.

Ett workflow ska innehålla:

## Trigger

Exempel:

- order skapad,
- order importerad,
- lagerorder färdig,
- akut transport skapad,
- förare avbryter,
- försening upptäcks,
- leveransbevis saknas.

## Villkor

Exempel:

```text
transport_type = pallet
country = SE
service_level = express
customer_tier = priority
```

## Kvalificering

Exempel:

```text
vehicle_type = truck
pallet_capacity >= 18
maximum_distance <= 50 km
certificate = adr
contract_status = active
```

## Ranking

Exempel:

```text
ETA: 40 %
Pris: 25 %
Punktlighet: 20 %
Acceptansgrad: 10 %
CO₂: 5 %
```

## Erbjudandestrategi

Exempel:

```text
Skicka till tre kandidater
Första giltiga acceptansen vinner
Svarstid: 60 sekunder
```

## Eskalering

Exempel:

```text
Ingen accepterar
→ utöka radien
→ inkludera externa åkerier
→ höj erbjudandet
→ informera transportledningen
```

## Slutåtgärder

- skicka webhook,
- uppdatera ERP,
- avisera kund,
- skapa dokument,
- skapa fakturaunderlag,
- uppdatera KPI.

Workflows ska versionshanteras så att befintliga transporter fortsätter använda den version som gällde när transporten skapades.

---

# 12. Matchningsmotorn

Matchningsmotorn ska först filtrera bort alla resurser som inte uppfyller obligatoriska krav.

## Hårda krav

- fordonstyp,
- släptyp,
- vikt,
- volym,
- pallkapacitet,
- temperatur,
- ADR,
- miljöklass,
- certifieringar,
- försäkringar,
- tillstånd,
- geografiskt område,
- kundavtal,
- tillgänglighet,
- tidsfönster,
- arbetstid,
- maxavstånd,
- tullkompetens,
- specialutrustning,
- språkkrav.

Resurser som inte uppfyller hårda krav får aldrig rankas eller erbjudas transporten.

## Rankingfaktorer

Kvalificerade resurser kan rankas utifrån:

- avstånd,
- beräknad ankomsttid,
- pris,
- kapacitet,
- historisk punktlighet,
- acceptansgrad,
- kundpreferens,
- transportörsprestanda,
- CO₂,
- tomkörning,
- arbetstidsrisk,
- SLA-risk.

Systemet ska kunna förklara varje beslut.

Exempel:

```text
Förare A exkluderades:
ADR-certifikat saknas.

Förare B rankades högst:
7 minuter från hämtning.
Korrekt fordon.
Ledig kapacitet.
98 procent historisk punktlighet.
```

Första versionen ska vara deterministisk och regelbaserad. AI får senare användas för prognoser och rekommendationer, men får aldrig kringgå hårda krav.

---

# 13. Dispatchmotorn

Systemet ska stödja flera tilldelningsstrategier:

```text
direct_assignment
first_valid_acceptance
sequential_offer
wave_broadcast
best_score_automatic
carrier_accepts_then_assigns_driver
lowest_valid_bid
manual_selection
scheduled_route_assignment
```

## Broadcast

Alla kvalificerade kandidater i en grupp får erbjudandet samtidigt.

## Sekventiell dispatch

Den högst rankade kandidaten får erbjudandet först. Därefter går det vidare.

## Dispatch i vågor

Exempel:

```text
Våg 1: tre förare inom 10 km
Våg 2: fem förare inom 25 km
Våg 3: externa åkerier
Våg 4: manuell eskalering
```

## Transportör först

Ett åkeri accepterar uppdraget och väljer därefter egen förare och fordon.

## Automatisk bäst poäng

Systemet tilldelar automatiskt till kandidaten med bäst giltiga poäng.

## Bud eller tender

Budgivning ska vara en separat modul med:

- sista svarstid,
- budbelopp,
- valuta,
- kapacitetsbekräftelse,
- villkor,
- validering,
- tilldelningsbeslut,
- dokumenterad beslutsgrund.

---

# 14. Första giltiga acceptansen

Detta är en affärskritisk funktion.

Mobilappen eller webbklienten får inte direkt uppdatera transporten.

Klienten ska anropa en Supabase RPC-funktion:

```text
dispatch.accept_offer(
  offer_id,
  expected_version,
  device_request_id
)
```

RPC-funktionen ska i en och samma databastransaktion:

1. Verifiera användaren.
2. Verifiera organisationen.
3. Verifiera att föraren fick erbjudandet.
4. Verifiera att erbjudandet är aktivt.
5. Verifiera att erbjudandet inte gått ut.
6. Verifiera att transporten fortfarande är tillgänglig.
7. Verifiera att föraren fortfarande är kvalificerad.
8. Kontrollera idempotency key.
9. Låsa transporten.
10. Skapa tilldelningen.
11. Stänga övriga erbjudanden.
12. Registrera vinnaren.
13. Skapa domänhändelse.
14. Skapa auditlogg.
15. Returnera slutligt resultat.

Databasen ska dessutom ha en unik constraint som förhindrar mer än en aktiv tilldelning per transport.

Förlorande acceptansförsök ska returnera en stabil felkod:

```json
{
  "accepted": false,
  "reason": "assignment_already_taken"
}
```

---

# 15. Ruttplanering

Systemet ska skilja mellan:

- navigation,
- ruttoptimering,
- dispatchoptimering.

Ruttmotorn ska kunna hantera:

- flera stopp,
- hämtning och leverans,
- tidsfönster,
- servicetid,
- lastkapacitet,
- vikt,
- volym,
- fordonsrestriktioner,
- färjor,
- miljözoner,
- vägavgifter,
- depåer,
- raster,
- förarens arbetstid,
- omlastning,
- returflöden,
- samlastning.

Systemet ska kunna:

- skapa dagsrutter,
- optimera stoppordning,
- lägga till akutstopp,
- räkna om vid försening,
- föreslå omfördelning,
- minimera tomkörning,
- identifiera samlastning.

Kart- och ruttleverantören ska ligga bakom en intern adapter så att Google Maps, HERE eller Mapbox kan användas beroende på land eller kund.

---

# 16. Supabase-arkitektur

Supabase ska vara databas och central backendplattform.

## Teknikval

```text
Webb: Next.js och React
Mobil: React Native/Expo
Databas: Supabase Postgres
Autentisering: Supabase Auth
Behörighet: RLS och RBAC
Geodata: PostGIS
Realtid: Supabase Realtime Broadcast
Filer: Supabase Storage
Serverfunktioner: Supabase Edge Functions
Köer: Supabase Queues/pgmq
Schemaläggning: pg_cron och Edge Functions
Hemligheter: Supabase Vault och Edge Function secrets
```

## Databasscheman

Databasen bör delas logiskt:

```text
app
fleet
dispatch
tracking
documents
billing
integration
audit
configuration
```

Alla tenantägda tabeller ska ha en säker koppling till `organization_id`.

Databasen ska vara sanningskällan för:

- transportstatus,
- erbjudanden,
- tilldelningar,
- ekonomi,
- behörigheter,
- audit,
- dokumentmetadata,
- integrationshändelser.

---

# 17. Centrala databasdomäner

## Plattform

- organizations,
- organization_units,
- depots,
- organization_members,
- users,
- roles,
- permissions,
- subscriptions,
- entitlements,
- configuration_versions.

## Fleet

- drivers,
- driver_availability,
- driver_shifts,
- vehicles,
- trailers,
- equipment,
- certifications,
- insurance_records.

## Transport

- customers,
- transport_orders,
- shipments,
- packages,
- stops,
- locations,
- time_windows,
- requirements,
- transport_status_events.

## Dispatch

- dispatch_runs,
- dispatch_candidates,
- dispatch_offers,
- offer_recipients,
- assignments,
- dispatch_escalations,
- qualification_results,
- ranking_results.

## Tracking

- driver_positions,
- tracking_events,
- geofences,
- eta_updates,
- route_snapshots.

## Dokument

- document_records,
- document_versions,
- proof_of_delivery,
- signatures,
- incident_photos,
- transport_documents.

## Ekonomi

- rate_agreements,
- rate_versions,
- charge_lines,
- customer_invoice_bases,
- carrier_settlements,
- adjustments,
- disputes.

## Integration

- integration_clients,
- api_credentials,
- idempotency_records,
- domain_events,
- webhook_subscriptions,
- webhook_deliveries,
- import_jobs,
- export_jobs,
- adapter_configurations.

## Workflow

- workflow_definitions,
- workflow_versions,
- workflow_triggers,
- workflow_conditions,
- workflow_steps,
- workflow_transitions,
- workflow_executions,
- dispatch_policies,
- ranking_policies,
- escalation_policies,
- industry_packs.

---

# 18. RLS och RBAC

RLS ska aktiveras på alla exponerade tenanttabeller.

Minsta roller:

```text
platform_superadmin
platform_support
tenant_owner
tenant_admin
operations_manager
dispatcher
route_planner
carrier_admin
carrier_dispatcher
driver
customer_admin
customer_booker
warehouse_operator
finance
auditor
read_only
integration_service
```

Grundregler:

- förare ser endast egna erbjudanden och tilldelningar,
- förare ser endast nödvändig transportdata,
- kunder ser endast egna transporter,
- åkerier ser endast egen organisation,
- transportledning ser endast tillåtna depåer och regioner,
- ekonomiroller behöver inte se full GPS-historik,
- support har ingen permanent åtkomst,
- supportåtkomst ska vara tidsbegränsad och loggad,
- `service_role` får aldrig användas i klienten.

Behörigheter ska kontrolleras mot aktuell databasdata och inte enbart gamla JWT-claims.

---

# 19. Realtime och GPS

Supabase Realtime Broadcast ska användas för:

- nya erbjudanden,
- acceptansresultat,
- statusändringar,
- kartuppdateringar,
- avvikelser,
- chatt,
- kontrollcenter.

Privata kanaler kan exempelvis vara:

```text
organization:{organization_id}
driver:{driver_id}
transport:{transport_id}
dispatch:{dispatch_run_id}
carrier:{carrier_id}
```

GPS ska hanteras med:

- adaptiv uppdateringsfrekvens,
- tydlig start och stopp,
- retention,
- geofencing,
- behörighetsstyrning,
- integritetsregler,
- offlinekö,
- misstänkt manipulationsdetektering.

GPS ska inte sparas med maximal frekvens permanent om verksamheten inte kräver det.

---

# 20. API-first arkitektur

Plattformens egna webb- och mobilappar ska använda samma affärs-API som externa integrationer.

Det externa API:t ska ligga framför databasen genom Edge Functions eller ett dedikerat API-lager.

Exempel:

```text
https://api.produktnamn.com/v1
```

## API-krav

Alla endpoints ska ha:

- versionshantering,
- autentisering,
- scopes,
- tenantidentifiering,
- idempotens,
- request-id,
- korrelations-id,
- validerade scheman,
- standardiserade fel,
- pagination,
- filtrering,
- sortering,
- rate limiting,
- audit,
- OpenAPI 3.1-dokumentation,
- sandboxmiljö.

## Minsta API

```text
POST   /v1/transport-orders
GET    /v1/transport-orders
GET    /v1/transport-orders/{id}
PATCH  /v1/transport-orders/{id}
POST   /v1/transport-orders/{id}/cancel
POST   /v1/transport-orders/{id}/dispatch

GET    /v1/dispatch-runs/{id}
GET    /v1/offers
POST   /v1/offers/{id}/accept
POST   /v1/offers/{id}/reject

GET    /v1/assignments/{id}
POST   /v1/assignments/{id}/status-events
POST   /v1/assignments/{id}/incidents
POST   /v1/assignments/{id}/documents
POST   /v1/assignments/{id}/proof-of-delivery

GET    /v1/drivers
GET    /v1/vehicles
GET    /v1/carriers
GET    /v1/routes/{id}
GET    /v1/transport-orders/{id}/timeline
GET    /v1/transport-orders/{id}/tracking

POST   /v1/webhook-subscriptions
GET    /v1/webhook-subscriptions
DELETE /v1/webhook-subscriptions/{id}
POST   /v1/webhook-deliveries/{id}/replay
```

## Idempotens

Alla kritiska skrivningar ska kräva:

```text
Idempotency-Key
```

Samma nyckel och samma payload ska returnera samma svar.

Samma nyckel med ändrad payload ska avvisas.

## Standardiserade fel

```json
{
  "error": {
    "code": "assignment_already_taken",
    "message": "The transport assignment has already been accepted.",
    "request_id": "req_...",
    "details": {}
  }
}
```

Felkoden ska alltid vara språkneutral.

---

# 21. Webhooks

Affärskritiska webhooks ska byggas med transactional outbox.

Flödet:

```text
Affärsförändring
→ domain_event skapas i samma databastransaktion
→ transaktionen committas
→ event läggs i Supabase Queue
→ webhookworker skickar
→ resultat lagras
→ retry eller dead-letter vid fel
```

Webhooks får inte skickas direkt inne i användarens transaktion.

## Webhookpayload

```json
{
  "id": "evt_...",
  "type": "transport.delivery.completed",
  "version": "1",
  "created_at": "2026-07-20T14:30:00Z",
  "organization_id": "org_...",
  "resource_id": "trp_...",
  "request_id": "req_...",
  "data": {}
}
```

## Headers

```text
X-Webhook-Id
X-Webhook-Timestamp
X-Webhook-Signature
X-Webhook-Version
X-Request-Id
```

Signering ska ske med HMAC-SHA256 över rå body och timestamp.

## Leveransregler

- HTTPS,
- unik event-id,
- minst en gång-leverans,
- exponential backoff,
- timeout,
- retry,
- dead-letter,
- leveranshistorik,
- manuell replay,
- roterbara hemligheter,
- versionshanterade event,
- mottagaren måste hantera dubletter.

## Webhookkatalog

```text
transport.created
transport.updated
transport.cancelled
transport.ready_for_dispatch

dispatch.started
dispatch.no_candidate_found
dispatch.escalated
dispatch.completed

offer.created
offer.sent
offer.accepted
offer.rejected
offer.expired
offer.withdrawn

assignment.created
assignment.reassigned
assignment.cancelled

driver.en_route_to_pickup
pickup.arrived
pickup.completed
delivery.en_route
delivery.arrived
delivery.completed

eta.updated
delay.detected
incident.created
incident.resolved

proof_of_delivery.created
document.created
invoice_basis.ready
carrier_settlement.ready
```

---

# 22. Bakgrundsköer

Följande ska hanteras asynkront via Supabase Queues:

```text
outbound-webhooks
push-notifications
sms-notifications
email-notifications
erp-imports
erp-exports
document-processing
dispatch-escalations
route-calculations
eta-recalculations
billing-calculations
audit-exports
```

Schemalagda jobb ska hantera:

- utgångna erbjudanden,
- dispatcheskalering,
- saknade GPS-signaler,
- SLA-risk,
- saknade leveransbevis,
- utgående certifikat,
- misslyckade integrationer,
- webhookretries,
- datarensning,
- rapportgenerering.

---

# 23. Integrationer

Externa system får aldrig skriva direkt mot interna tabeller.

Flödet ska vara:

```text
Externt system
→ integrationsadapter
→ canonical data model
→ validering
→ Order Engine
→ Workflow Engine
```

Återrapportering:

```text
Domänhändelse
→ transactional outbox
→ webhook eller adapter
→ externt system
```

Prioriterade integrationer:

## Fas 1

- REST API,
- webhooks,
- CSV/XLSX,
- SFTP,
- generisk ERP-adapter,
- e-postbaserad orderimport,
- Fortnox,
- Visma,
- Business Central,
- karttjänst,
- SMS,
- e-post,
- push.

## Fas 2

- SAP,
- Dynamics 365,
- Monitor ERP,
- Jeeves,
- Pyramid,
- WMS-system,
- TMS-system,
- nShift,
- telematikleverantörer,
- fordonsdata,
- färdskrivare.

## Fas 3

- eCMR,
- eFTI,
- Peppol,
- tullsystem,
- transportbörser,
- IoT-temperaturgivare,
- internationella transportnätverk.

---

# 24. Dokument och leveransbevis

Supabase Storage ska använda privata buckets:

```text
transport-documents
proof-of-delivery
incident-photos
driver-certificates
vehicle-documents
customer-exports
```

Varje dokument ska ha:

- organisation,
- transport,
- dokumenttyp,
- uppladdare,
- MIME-typ,
- storlek,
- checksumma,
- versionsnummer,
- originalspråk,
- retention,
- virusskanningsstatus.

Leveransbevis kan innehålla:

- mottagarnamn,
- signatur,
- foton,
- GPS-position,
- tidsstämpel,
- avvikelse,
- dokument,
- streckkod.

Dokument ska normalt versionshanteras och inte skrivas över.

Storage-backup måste hanteras separat från databasbackup.

---

# 25. Ekonomi och pris

Systemet ska kunna beräkna två separata ekonomiska flöden:

1. Vad kunden ska betala.
2. Vad transportören eller föraren ska få.

Prisregler kan baseras på:

- grundpris,
- kilometer,
- tid,
- zon,
- vikt,
- volym,
- stopp,
- väntetid,
- kväll,
- helg,
- express,
- temperatur,
- ADR,
- bränsletillägg,
- tullar,
- färjor,
- vägavgifter,
- trängselskatt.

Prisavtal ska versionshanteras.

En äldre transport får aldrig räknas om med ett senare prisavtal.

Systemet ska stödja:

- flera valutor,
- kundvaluta,
- transportörsvaluta,
- valutakurser,
- moms och lokala skatter,
- manuella korrigeringar,
- kreditnotor,
- tvister,
- godkännandeflöden.

---

# 26. Carrier Network

Första versionen ska använda privata transportörsnätverk per kund.

Företaget ska hantera:

- godkända åkerier,
- avtal,
- priser,
- geografier,
- certifikat,
- prestation,
- SLA.

En global gemensam transportörsmarknadsplats ska betraktas som en senare produktmodul.

Den kräver:

- KYB/KYC,
- försäkringskontroll,
- betalningsflöden,
- tvister,
- bedrägeriskydd,
- rating,
- marknadsplatsavtal.

---

# 27. Branschpaket

Branschpaket ska vara konfiguration och mallar, inte separata kodbaser.

## Last-mile och bud

- snabb broadcast,
- kort acceptanstid,
- täta GPS-uppdateringar,
- mottagaraviseringar.

## Åkeri och gods

- pall,
- vikt,
- volym,
- släp,
- CMR/eCMR,
- transportörsavtal.

## Byggtransport

- kranbil,
- specialfordon,
- arbetsplatsvillkor,
- väntetid,
- fotodokumentation.

## 3PL

- WMS-trigger,
- lastningsfönster,
- transportörsval,
- tracking tillbaka till ERP/WMS.

## Kommunala uppdrag

- ramavtal,
- geografiska områden,
- SLA,
- beredskap,
- entreprenörsregister,
- revisionsspår.

Varje paket kan innehålla:

- workflowmallar,
- formulärmallar,
- dokumentmallar,
- KPI-mallar,
- integrationsmallar,
- matchningsregler.

---

# 28. Notifieringsmotor

Notifieringsordningen ska kunna vara:

```text
Realtime
→ push
→ lokal appnotis
→ SMS
→ e-post
→ manuell eskalering
```

Systemet ska hantera:

- flera enheter per användare,
- ogiltiga tokens,
- utloggning,
- språk,
- tidszon,
- kommunikationspreferenser,
- tyst läge,
- kritiska notiser,
- notifieringshistorik,
- reservkanaler.

---

# 29. Dataimport och export

Nya kunder ska kunna importera:

- förare,
- fordon,
- kunder,
- adresser,
- prisavtal,
- transporter,
- certifikat.

Importen ska ha:

- förhandsgranskning,
- validering,
- felrapport,
- dubblettkontroll,
- idempotens,
- rollback.

Kunden ska kunna exportera:

- transporter,
- GPS-data,
- dokument,
- leveransbevis,
- användare,
- fordon,
- priser,
- auditloggar.

Systemet ska ha processer för:

- uppsägning,
- dataöverlämning,
- retention,
- anonymisering,
- radering.

---

# 30. Säkerhet

Utöver RLS och RBAC ska systemet ha:

- MFA,
- SSO för enterprise,
- API-scopes,
- rate limiting,
- bot- och abuse-skydd,
- API-nyckelrotation,
- hemlighetsrotation,
- sessionshantering,
- enhetsregistrering,
- filskanning,
- säkerhetsheaders,
- dependency scanning,
- penetrationstest,
- audit av Edge Functions,
- skydd mot IDOR,
- skydd mot cross-tenant-läckage,
- tidsbegränsad supportåtkomst.

---

# 31. Global drift

Första versionen kan använda ett EU-baserat Supabase-projekt.

När data residency krävs ska arkitekturen stödja:

- EU-projekt,
- Nordamerika-projekt,
- APAC-projekt,
- globalt control plane,
- tenant routing till rätt region,
- regionala Edge Functions,
- regionala integrationsworkers.

Supabase Read Replicas kan användas för läslast, men inte som multi-master.

Alla tekniska tidsstämplar ska lagras i UTC.

Dessutom ska följande sparas där det behövs:

- lokal tidszon,
- hämtningsplatsens tidszon,
- leveransplatsens tidszon,
- depåns tidszon.

Pengar ska lagras i minor units tillsammans med valutakod.

Adresser ska stödja internationella format.

---

# 32. Drift, observability och katastrofåterställning

Systemet ska ha:

- strukturerade loggar,
- metrics,
- tracing,
- error tracking,
- köövervakning,
- webhookövervakning,
- integrationsstatus,
- databasövervakning,
- säkerhetslarm,
- statusportal.

Varje request och transportflöde ska kunna följas med:

```text
request_id
correlation_id
event_id
transport_order_id
```

Backup och återställning ska omfatta:

- Supabase PITR,
- databasbackup,
- separat Storage-backup,
- återställningstest,
- korrupt migration,
- felaktig massuppdatering,
- regionfel,
- förlorade kömeddelanden,
- misslyckad integration.

Backup räknas inte som fungerande förrän återställning testats.

---

# 33. Icke-funktionella krav

Minimikrav ska definieras och belastningstestas.

Exempel:

```text
API p95: under 500 ms
Acceptans-RPC: under 1 sekund
Dispatchstart: under 3 sekunder
Upptid: minst 99,9 procent
RPO: högst 15 minuter
RTO: högst 2 timmar
```

Krav ska även sättas för:

- samtidiga användare,
- samtidiga acceptansförsök,
- transporter per dygn,
- GPS-punkter per sekund,
- webhookvolym,
- filstorlek,
- köfördröjning,
- ruttberäkning,
- rapportgenerering.

---

# 34. Tillgänglighet

Webb och mobil ska stödja:

- tangentbordsnavigering,
- skärmläsare,
- textskalning,
- tillräcklig kontrast,
- tydliga felmeddelanden,
- stora tryckytor,
- färgblindhet,
- statusar som inte endast kommuniceras med färg.

---

# 35. Abonnemang och kommersiell modell

Plattformen ska kunna debitera utifrån:

- antal förare,
- antal fordon,
- antal transporter,
- API-volym,
- antal depåer,
- aktiverade moduler,
- integrationsnivå,
- dataregion,
- supportnivå.

Systemet ska stödja:

- trial,
- abonnemang,
- uppgradering,
- nedgradering,
- övertrassering,
- tilläggsmoduler,
- uppsägning,
- tenantblockering utan dataförlust.

Intäktsmodellen kan bestå av:

- grundabonnemang,
- transaktionsavgift,
- integrationsavgift,
- white-label-avgift,
- enterpriselicens,
- premium-SLA,
- avancerad ruttoptimering,
- pris- och avräkningsmodul.

---

# 36. KPI:er och kundnytta

Systemet ska mäta:

- tid från order till tilldelning,
- acceptanstid,
- acceptansgrad,
- första erbjudandets acceptansgrad,
- punktlig hämtning,
- punktlig leverans,
- antal manuella ingripanden,
- tomkörning,
- fordonsutnyttjande,
- väntetid,
- leveransbevisgrad,
- tid till fakturaunderlag,
- kostnad per transport,
- marginal per transport,
- SLA per transportör.

Viktigaste övergripande mätvärdet:

> Andel transporter som går från order till fakturaunderlag utan manuell handpåläggning.

Det kan kallas:

```text
No-touch transport rate
```

## Exempel på tidsbesparing

Om ett manuellt flöde tar cirka 13 minuter per transport och automatiseringen minskar tiden till 2–4 minuter kan 9–11 minuter sparas per transport.

Vid 200 transporter per dag motsvarar det ungefär:

```text
30–37 arbetstimmar per dag
```

Vinsten kan användas till:

- större transportvolym,
- lägre övertid,
- snabbare kundservice,
- bättre planering,
- färre fel,
- mer aktiv avvikelsehantering.

Den exakta nyttan ska verifieras i pilot.

---

# 37. Pilot

Första piloten bör omfatta:

- en transportkund,
- 10–30 förare,
- 1–3 transporttyper,
- en region,
- ett orderflöde,
- ett dispatchflöde,
- ett statusflöde,
- leveransbevis,
- återrapportering.

Mät före och efter:

- tid per order,
- antal telefonsamtal,
- tid till tilldelning,
- förseningar,
- saknade leveransbevis,
- faktureringsfördröjning,
- tomkörning.

Exempel på pilotmål:

```text
70 procent automatiskt skapade transportorder
60 procent tilldelade utan manuell kontakt
95 procent digitala leveransbevis
30 procent kortare tid till tilldelning
50 procent färre statussamtal
90 procent fakturaunderlag samma dag
```

---

# 38. Testkrav

Minst följande ska testas automatiskt:

- två förare accepterar samtidigt,
- hundra förare accepterar samtidigt,
- samma order skickas flera gånger,
- tenant A försöker läsa tenant B,
- webhook skickas flera gånger,
- webhookmottagaren är nere,
- queue consumer kraschar,
- Edge Function kraschar,
- mobilappen är offline,
- GPS slutar fungera,
- push kommer för sent,
- förare byter telefon,
- transport avbryts under offlinearbete,
- workflow uppdateras medan transport är aktiv,
- språk ändras,
- tidszon och sommartid ändras,
- flera valutor används,
- dokument är för stora,
- skadliga filer laddas upp,
- backup återställs,
- RLS testas för varje roll,
- idempotency key återanvänds med ändrad payload.

---

# 39. Appdistribution

Mobilappen ska ha:

- Apple App Store-flöde,
- Google Play-flöde,
- testmiljö,
- beta,
- staged rollout,
- crash reporting,
- deep links,
- versionskontroll,
- minsta tillåtna version,
- tvingad uppdatering vid säkerhetsfel,
- stöd för enheter utan Google Play Services där det krävs.

---

# 40. Vad som inte ska byggas först

Första versionen ska inte försöka bli:

- fullständigt ERP,
- komplett ekonomisystem,
- komplett WMS,
- komplett tullplattform,
- global öppen transportbörs,
- fordonsunderhållssystem,
- löneplattform,
- helt autonom AI-planerare.

Kärnan ska först vara:

```text
Orderintegration
+ workflow
+ matchning
+ dispatch
+ mobilapp
+ tracking
+ leveransbevis
+ API
+ webhooks
+ återrapportering
```

---

# 41. Byggordning

## Fas 1: Teknisk grund

- Supabase-projekt,
- lokalt, staging och produktion,
- migrationsstruktur,
- Auth,
- tenants,
- RLS,
- RBAC,
- audit,
- språk och region,
- grundläggande observability.

## Fas 2: Transportkärna

- kunder,
- förare,
- fordon,
- transportörer,
- transportorder,
- stopp,
- krav,
- statusmaskin,
- dokument.

## Fas 3: Workflow och dispatch

- workflowmotor,
- kvalificering,
- ranking,
- dispatch,
- erbjudanden,
- första giltiga acceptans,
- eskalering,
- återdispatch.

## Fas 4: Webb och mobil

- kontrollcenter,
- företagsadmin,
- förarapp,
- push,
- GPS,
- offline,
- dokument,
- signatur,
- leveransbevis.

## Fas 5: API och integration

- API gateway,
- OpenAPI,
- idempotens,
- webhooks,
- transactional outbox,
- queues,
- import och export,
- standardadaptrar.

## Fas 6: Kommersiella portaler

- kundportal,
- åkeriportal,
- white-label,
- abonnemang,
- användningsmätning.

## Fas 7: Ekonomi

- prisavtal,
- kunddebitering,
- transportörsavräkning,
- fakturaunderlag,
- tvister,
- korrigeringar.

## Fas 8: Optimering och expansion

- avancerad ruttoptimering,
- prediktiv ETA,
- AI-rekommendationer,
- fler språk,
- fler regioner,
- branschpaket,
- eCMR/eFTI,
- transportörsmarknadsplats.

---

# 42. Obligatoriska implementationdokument

Innan utvecklingen kan anses helt styrd ska mastern brytas ned i följande dokument:

1. Databasmodell och migrationsspecifikation.
2. RLS- och RBAC-matris.
3. Transport-state machine.
4. Dispatch-state machine.
5. Workflowmotor och regelschema.
6. OpenAPI 3.1-specifikation.
7. Webhookkatalog med fullständiga payloads.
8. Mobil offline- och synkprotokoll.
9. Canonical integrationsmodell.
10. Skärm- och navigationsstruktur.
11. Notifieringsmatris.
12. Pris- och avtalsmodell.
13. Test- och acceptansmatris.
14. Drift- och katastrofplan.
15. Fasad implementeringsbacklog.

---

# 43. Definition of Done

Systemet är inte klart endast för att webbappen byggs eller att builden är grön.

Första produktionsversionen är klar när:

- tenantisolering är verifierad,
- RLS-tester är gröna,
- två samtidiga acceptanser aldrig skapar dubbla vinnare,
- mobilappen fungerar online och offline,
- push och reservkanaler fungerar,
- GPS och geofencing fungerar,
- transport kan genomföras från order till POD,
- API är dokumenterat och versionshanterat,
- webhooks har retry och replay,
- integrationer är idempotenta,
- auditlogg är komplett,
- backup har återställningstestats,
- svenska och engelska fungerar genom hela systemet,
- alla kritiska flöden är belastningstestade,
- pilotens acceptanskriterier är uppnådda.

---

# Slutlig målbild

Systemet ska byggas som:

> En global, Supabase-baserad, multi-tenant och API-first transportplattform med Next.js-webb, React Native-app, konfigurerbar workflowmotor, intelligent matchning, transaktionssäker dispatch, GPS, ruttplanering, dokumentation, ekonomisk återrapportering, öppna API:er och robusta webhooks.

Skillnader mellan kunder och branscher ska lösas genom:

```text
konfiguration
+ workflows
+ moduler
+ branschpaket
+ mallar
+ behörigheter
+ integrationsadaptrar
```

Säkerhet, dataintegritet, tenantisolering, acceptanslåsning, audit och idempotens ska alltid vara hårt styrda i databas och backend.

Detta är den samlade masterkravspecifikationen för hur plattformen ska positioneras, fungera och byggas.
