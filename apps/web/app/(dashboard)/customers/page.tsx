import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Transportköpare"
      title="Kunder"
      description="Kunder, bokningsmallar, kommunikationsspråk och API-/portalåtkomst."
      primaryAction="Ny kund"
      items={[
        {"title": "Aktiva kunder", "description": "Kundspecifika workflows, SLA och prisavtal.", "badge": "31 kunder"},
        {"title": "Bokningsmallar", "description": "Återanvändbara rutter, krav och tidsfönster.", "badge": "17 mallar"},
        {"title": "Portalåtkomst", "description": "Avgränsad åtkomst till egna transporter och dokument.", "badge": "22 användare"}
      ]}
    />
  );
}
