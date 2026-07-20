# Test- och acceptansmatris

## Säkerhet

- tenant A kan inte läsa eller referera tenant B;
- varje roll testas med positiva och negativa RLS-fall;
- service role förekommer aldrig i klientbundle;
- IDOR-, storage-path- och API-scope-test;
- tidsbegränsad supportåtkomst upphör automatiskt.

## Samtidighet och idempotens

- 2 och 100 samtidiga acceptansförsök ger exakt en aktiv assignment;
- samma device request returnerar samma svar;
- samma idempotency key + annan payload avvisas;
- dubblettorder från ERP skapar inte ny transport;
- webhookdubletter behåller samma event-ID.

## Mobil och tracking

- offline status/POD/GPS synkas i ordning;
- avbruten transport avvisar gamla offlinehändelser;
- pushförsening ändrar inte serverstate;
- telefonbyte och tokenrotation;
- GPS-bortfall, geofence och spoofingflagga.

## Drift

- workercrash lämnar jobbet återtagbart;
- mottagare nere leder till retry/dead-letter/replay;
- skadlig/stor fil blockeras;
- restore från databas + separat Storage-backup;
- belastning mot p95, queue lag och GPS-volym.
