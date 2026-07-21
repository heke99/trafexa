# RLS- och RBAC-matris

| Roll                | Transport                        | Dispatch         | Fleet       | Dokument            | Ekonomi | Integration | Audit |
| ------------------- | -------------------------------- | ---------------- | ----------- | ------------------- | ------- | ----------- | ----- |
| tenant_owner        | full                             | full             | full        | full                | full    | full        | read  |
| tenant_admin        | create/update/read               | manage           | full        | full                | –       | full        | –     |
| operations_manager  | full operativ                    | full             | read        | full                | –       | read        | –     |
| dispatcher          | create/update/read               | full             | read        | read                | –       | –           | –     |
| route_planner       | update/read                      | read             | read        | –                   | –       | –           | –     |
| driver              | endast tilldelat                 | egna erbjudanden | egen profil | tilldelade dokument | –       | –           | –     |
| finance             | read                             | –                | –           | read                | full    | –           | –     |
| auditor             | read                             | read             | –           | –                   | read    | read        | read  |
| read_only           | read                             | read             | read        | read                | –       | –           | –     |
| integration_service | create/update/read via API-scope | –                | –           | –                   | –       | status      | –     |

## Hårda regler

- RLS är både aktiverad och `FORCE ROW LEVEL SECURITY` på tenanttabeller.
- Klienter får inte använda `service_role`.
- Behörighet läses från aktuell databas, inte enbart JWT-claims.
- Supportåtkomst kräver tidsbegränsad grant med orsak och audit.
- Förare kan bara läsa erbjudanden där deras driver-ID är mottagare.
- Kritiska tabeller för status, erbjudanden och assignments har inga direkta skrivpolicys; RPC används.
- Secret-kolumner exponeras endast via säkra views som utelämnar hemligheter.
