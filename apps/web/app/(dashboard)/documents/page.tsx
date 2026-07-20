import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Spårbar dokumentation"
      title="Dokument"
      description="Privata, versionshanterade transportdokument, incidentbilder och leveransbevis."
      primaryAction="Ladda upp dokument"
      items={[
        {"title": "Leveransbevis", "description": "Signatur, foto, GPS och mottagare.", "badge": "97,4% klara"},
        {"title": "Transportdokument", "description": "CMR, instruktioner och kundbilagor.", "badge": "286 filer"},
        {"title": "Virusskanning", "description": "Karantän och säker publicering.", "badge": "0 blockerade"}
      ]}
    />
  );
}
