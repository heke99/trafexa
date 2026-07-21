import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="API-first"
      title="Integrationer"
      description="Anslut ERP, TMS, WMS, ekonomi, telematik och externa partners via adaptrar."
      primaryAction="Ny integration"
      items={[
        {
          title: "API-klienter",
          description: "Scopes, rotation, rate limiting och audit.",
          badge: "Livedata",
        },
        {
          title: "Webhooks",
          description: "Signerade leveranser med retry och replay.",
          badge: "Livedata",
        },
        {
          title: "Importjobb",
          description: "CSV/XLSX/SFTP med preview och rollback.",
          badge: "Livedata",
        },
      ]}
    />
  );
}
