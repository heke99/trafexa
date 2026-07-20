# Webhookkatalog

Alla payloads använder samma envelope och skickas minst en gång. Mottagaren måste deduplicera på `id`.

```json
{
  "id": "event-uuid",
  "type": "transport.created",
  "version": "1",
  "created_at": "2026-07-20T14:30:00Z",
  "organization_id": "organization-uuid",
  "resource_id": "resource-uuid",
  "request_id": "req_uuid",
  "data": {}
}
```

## Eventfamiljer

- Transport: `transport.created`, `transport.updated`, `transport.cancelled`, `transport.ready_for_dispatch`, `transport.status_changed`, `transport.status_corrected`.
- Dispatch: `dispatch.started`, `dispatch.no_candidate_found`, `dispatch.escalated`, `dispatch.completed`.
- Offer: `offer.created`, `offer.sent`, `offer.accepted`, `offer.rejected`, `offer.expired`, `offer.withdrawn`.
- Assignment: `assignment.created`, `assignment.reassigned`, `assignment.cancelled`.
- Utförande: `driver.en_route_to_pickup`, `pickup.arrived`, `pickup.completed`, `delivery.en_route`, `delivery.arrived`, `delivery.completed`.
- Avvikelse: `eta.updated`, `delay.detected`, `incident.created`, `incident.resolved`.
- Dokument/ekonomi: `proof_of_delivery.created`, `document.created`, `invoice_basis.ready`, `carrier_settlement.ready`.

## Leverans

HMAC-SHA256 beräknas över `{timestamp}.{raw_body}`. Headers: `X-Webhook-Id`, `X-Webhook-Timestamp`, `X-Webhook-Signature`, `X-Webhook-Version`, `X-Request-Id`. Retry använder exponential backoff och går till dead-letter efter tio misslyckade försök. Replay återställer en leverans via auditerad RPC.
