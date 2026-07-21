# Security, privacy and incident operations

- MFA krävs för tenant owners, admins, finance och plattformsroller.
- SSO/OIDC/SAML konfigureras per enterprise-tenant i Supabase Auth.
- Supportåtkomst kräver reason, scope, expiry och audit; permanent impersonation är förbjuden.
- GPS samlas endast under aktivt uppdrag och aktiv tracking session. Standardretention är 90 dagar, med tenant-/juridikstyrd avvikelse.
- Dokument ligger privat, laddas upp med kortlivad signed URL, placeras i karantän och blir användbara först efter skanning.
- API-nycklar visas en gång, hash-lagras och kan roteras/revokeras.
- Webhookhemligheter lagras i Vault och roteras versionsvis.
- Incidenter klassificeras, containas, bevarar auditbevis och rapporteras enligt avtal och GDPR.
- DSAR/export, radering, anonymisering och legal hold körs som auditerade bakgrundsjobb.
