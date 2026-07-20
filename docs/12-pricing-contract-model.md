# Pris- och avtalsmodell

Kunddebitering och transportörsersättning är separata flöden och kan använda olika avtal, valuta och skatter.

## Versionering

- `rate_agreement` är avtalsidentiteten.
- `rate_version` är immutable efter publicering och har giltighetsperiod/checksumma.
- Varje `charge_line` lagrar referens till prisversion och full calculation snapshot.
- Redan genomförda transporter räknas aldrig om med senare prisversion.

## Regelkomponenter

Grundpris, kilometer, tid, zon, vikt, volym, stopp, väntetid, kväll, helg, express, temperatur, ADR, bränsle, tull, färja, vägavgift och trängselskatt.

## Kontroll

Manuella justeringar är separata rader med orsak, skapare och godkännande. Kredit, tvist och avräkningsändring skriver inte över ursprungliga charge lines. Valutakurs och skatteregler snapshotas när underlaget fastställs.
