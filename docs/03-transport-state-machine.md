# Transport-state machine

Standardkedjan är:

`draft → confirmed → ready_for_dispatch → dispatching → assigned → accepted → en_route_to_pickup → arrived_at_pickup → loading → loaded → en_route_to_delivery → arrived_at_delivery → unloading → delivered → proof_of_delivery_submitted → completed`

Alternativa terminala utfall är `cancelled`, `failed`, `delivery_failed`, `returned` och `partially_completed`.

## Genomförande

- Tillåtna övergångar finns i `app.allowed_transport_transitions`.
- `app.transition_transport_status` låser ordern, jämför `expected_version`, validerar roll eller aktiv förare, skapar status-event, domain event och audit i samma transaktion.
- Varje order har monoton `status_version`.
- Felaktig historik skrivs inte över. `app.correct_transport_status` skapar en ny korrigeringshändelse med referens till den felaktiga händelsen.
- Transporten behåller de workflow- och dispatchversioner som var publicerade när flödet startades.
