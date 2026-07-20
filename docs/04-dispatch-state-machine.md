# Dispatch-state machine

## Dispatch run

`pending → running → paused|completed|failed|cancelled`

## Offer

`pending → active → accepted|rejected|expired|withdrawn`

## Assignment

`active → completed|cancelled|reassigned`

## Samtidighet

`dispatch.accept_offer` genomför följande atomiskt:

1. autentiserar användaren och slår upp aktiv driverprofil;
2. låser erbjudandet;
3. verifierar mottagaren, status, utgångstid och version;
4. kontrollerar idempotens per erbjudande och enhetsrequest;
5. verifierar att kandidatens kvalificeringsresultat fortfarande är giltigt;
6. låser transportordern;
7. kontrollerar att ingen aktiv assignment finns;
8. skapar assignment;
9. accepterar vinnande offer och drar tillbaka övriga;
10. uppdaterar transportens status/version;
11. skapar status-, domän- och audithändelser.

Den partiella unika indexen `assignments_one_active_per_transport_uidx` är sista skyddet mot dubbel vinnare.
