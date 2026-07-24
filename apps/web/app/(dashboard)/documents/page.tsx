import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Spårbar dokumentation"
      title="Dokument"
      description="Privata, versionshanterade transportdokument, incidentbilder och leveransbevis."
      primaryAction="Ladda upp dokument"
      items={[
        {
          title: "Leveransbevis",
          description: "Signatur, foto, GPS och mottagare.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Transportdokument",
          description: "CMR, instruktioner och kundbilagor.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Virusskanning",
          description: "Karantän och säker publicering.",
          badge: "API-anslutning krävs",
        },
      ]}
    />
  );
}
