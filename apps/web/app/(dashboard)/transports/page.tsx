import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Transportflöde"
      title="Transporter"
      description="Skapa, validera, följa och korrigera transporter genom hela den versionshanterade statusmaskinen."
      primaryAction="Ny transport"
      items={[
        {"title": "Orderinkorg", "description": "API-, fil- och manuellt skapade order väntar på validering.", "badge": "12 nya"},
        {"title": "Aktiva transporter", "description": "Tilldelade och pågående uppdrag med live-ETA.", "badge": "38 aktiva"},
        {"title": "Avvikelser", "description": "Förseningar, misslyckade leveranser och korrigeringar.", "badge": "4 öppna"}
      ]}
    />
  );
}
