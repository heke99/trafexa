# Notifieringsmatris

| Händelse                | Primär kanal       | Reserv       | Mottagare           | Kritisk |
| ----------------------- | ------------------ | ------------ | ------------------- | ------- |
| nytt offer              | realtime + push    | SMS          | förare/åkeri        | ja      |
| offer löper snart ut    | lokal notis + push | –            | förare              | ja      |
| assignment accepterad   | realtime + push    | e-post       | förare, dispatch    | ja      |
| uppdrag ändrat/avbrutet | push               | SMS          | förare/åkeri        | ja      |
| nytt meddelande         | realtime + push    | –            | deltagare           | nej     |
| försening/SLA-risk      | realtime           | push/e-post  | dispatch, kund      | ja      |
| POD saknas              | push               | SMS/e-post   | förare, dispatch    | ja      |
| certifikat löper ut     | e-post + in-app    | push         | förare, fleet admin | nej     |
| webhook dead-letter     | in-app + e-post    | incidentlarm | integration admin   | ja      |

Mall väljs enligt användarspråk → mottagarspråk → organisationsspråk → plattformsfallback. Kritiska notiser respekterar inte tyst läge om tenantens policy och lokal lag tillåter det.
