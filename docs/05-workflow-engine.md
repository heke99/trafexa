# Workflowmotor och regelschema

Workflowdefinitioner är logiska identiteter. Varje publicering skapar en immutable `workflow_version` med checksumma. Transporten refererar versionens ID och påverkas inte av senare publiceringar.

## Definition

```json
{
  "trigger": { "event": "transport.ready_for_dispatch" },
  "conditions": [
    { "field": "service_level", "operator": "eq", "value": "express" }
  ],
  "qualification": [
    { "field": "vehicle_type", "operator": "eq", "value": "van", "hard": true }
  ],
  "ranking": {
    "eta": 0.4,
    "price": 0.25,
    "punctuality": 0.2,
    "acceptanceRate": 0.1,
    "co2": 0.05
  },
  "offer": { "strategy": "wave_broadcast", "acceptanceSeconds": 60 },
  "escalation": [
    { "afterSeconds": 60, "action": "expand_radius", "radiusMeters": 25000 }
  ],
  "actions": [{ "type": "emit_event", "event": "dispatch.started" }]
}
```

## Validering

- endast tillåtna fält och operatorer;
- typkontroll av värden;
- rankingvikter summerar till 1;
- hårda krav körs före ranking;
- ingen regel får inaktivera tenant/RLS/idempotens/audit;
- publicerad version är immutable;
- simulering mot exempelorder krävs före publicering.
