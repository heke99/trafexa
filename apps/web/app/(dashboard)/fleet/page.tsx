import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Resurskontroll"
      title="Fordon & förare"
      description="Hantera kapacitet, arbetspass, certifikat, försäkring och geografisk tillgänglighet."
      primaryAction="Lägg till resurs"
      items={[
        {
          title: "Förare",
          description: "Tillgänglighet, arbetstid och behörigheter.",
          badge: "Livedata",
        },
        {
          title: "Fordon",
          description: "Kapacitet, utrustning och miljöklass.",
          badge: "Livedata",
        },
        {
          title: "Certifikat",
          description: "Versionshanterade intyg och utgångsbevakning.",
          badge: "Livedata",
        },
      ]}
    />
  );
}
