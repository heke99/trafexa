# Mobil offline- och synkprotokoll

Varje lokal händelse innehåller:

- `client_event_id` – UUID och dedupliceringsnyckel;
- `device_id` – registrerad enhet;
- `transport_order_id` och `assignment_id`;
- `sequence_number` – monoton per uppdrag/enhet;
- `occurred_at_device` och serverns `received_at_server`;
- `payload_version`;
- `sync_status`;
- språkneutral `event_type` och payload.

## Konfliktregler

1. Servern är alltid sanningskälla.
2. Dublett med samma enhet/client-event markeras `duplicate`.
3. Händelse för inaktiv assignment avvisas.
4. Händelser sorteras per assignment och sekvens, men servern accepterar inte en olaglig state transition.
5. En annullerad transport gör senare offline-statusar ogiltiga.
6. Foton/signaturer laddas först till privat Storage; status skickas efter verifierad uppladdning.
7. Vid token- eller tenantbyte pausas kön tills identiteten åter verifierats.
