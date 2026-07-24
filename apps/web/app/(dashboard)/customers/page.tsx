import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Transportköpare"
      title="Kunder"
      description="Kunder, bokningsmallar, kommunikationsspråk och API-/portalåtkomst."
      primaryAction="Ny kund"
      items={[
        {
          title: "Aktiva kunder",
          description: "Kundspecifika workflows, SLA och prisavtal.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Bokningsmallar",
          description: "Återanvändbara rutter, krav och tidsfönster.",
          badge: "Konfigureras",
        },
        {
          title: "Portalåtkomst",
          description: "Avgränsad åtkomst till egna transporter och dokument.",
          badge: "API-anslutning krävs",
        },
      ]}
    />
  );
}
