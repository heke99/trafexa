import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Resurskontroll"
      title="Fordon & förare"
      description="Hantera kapacitet, arbetspass, certifikat, försäkring och geografisk tillgänglighet."
      primaryAction="Lägg till resurs"
      items={[
        {"title": "Förare", "description": "Tillgänglighet, arbetstid och behörigheter.", "badge": "64 förare"},
        {"title": "Fordon", "description": "Kapacitet, utrustning och miljöklass.", "badge": "48 fordon"},
        {"title": "Certifikat", "description": "Versionshanterade intyg och utgångsbevakning.", "badge": "3 varningar"}
      ]}
    />
  );
}
