# Trafexa production release runbook

## Miljöer

Fyra separata Supabase Cloud-projekt används: development, CI/test, staging och production. Production-referensen får aldrig finnas i utvecklares lokala `.env.local` och destruktiva resetkommandon ingår inte i repot.

## Release gate

1. Ren checkout och `npm ci`.
2. `npm run verify`.
3. Migrationer mot isolerat Supabase Cloud CI-projekt.
4. pgTAP, tenantisolering och 100 samtidiga acceptanser.
5. Stagingdeploy av webb, Edge Functions och mobil preview.
6. E2E order → dispatch → acceptans → GPS → POD → ekonomiskt underlag → webhook.
7. Providerkontroller för push, SMS, e-post, malware scanner och karttjänst.
8. Dokumenterad databas- och Storage-restore.
9. Penetrationstest utan öppna kritiska eller höga fynd.
10. Manuell production approval och dokumenterad rollbackpunkt.

## Rollback

Databasmigrationer är forward-only. Vid fel stoppas trafik, föregående webb/worker-release återställs, kompensationsmigration körs och outbox/köer återspelas idempotent. Ingen publicerad workflow-, dispatch- eller prisversion skrivs över.

## RPO/RTO

Mål: RPO högst 15 minuter och RTO högst 2 timmar. Faktiskt uppmätt resultat dokumenteras i `release-evidence/restore-YYYY-MM-DD.md` och krävs före go-live.
