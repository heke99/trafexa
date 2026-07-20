# Canonical integrationsmodell

Externa system skriver aldrig i interna tabeller. Varje adapter utför:

`source payload → autentisering → tenant → schema validation → mapping → canonical command → domain RPC → domain event → outbound mapping`

## Canonical order

- external system/source/reference;
- customer identity;
- transport type/service level/priority;
- stops med internationell adress, koordinat och tidszon;
- time windows;
- shipments/packages;
- hårda krav och metadata;
- requested currency;
- source payload checksum.

## Adapterkontrakt

- idempotency key från källan eller deterministiskt derivat;
- mappingversion sparas;
- rå payload kan arkiveras krypterat enligt retention;
- fel klassificeras i retryable och terminal;
- import har preview, dubblettkontroll, felrapport och rollback;
- outbound events använder transactional outbox;
- adapterstatus och senaste fel exponeras utan hemligheter.
