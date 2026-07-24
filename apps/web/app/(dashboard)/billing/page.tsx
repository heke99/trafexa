import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Ekonomiskt underlag"
      title="Ekonomi"
      description="Separera kunddebitering och transportörsavräkning med versionslåsta prisavtal."
      primaryAction="Skapa prisavtal"
      items={[
        {
          title: "Fakturaunderlag",
          description: "Klara charge lines efter genomförd transport.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Avräkningar",
          description: "Underlag till åkerier och förare.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Tvister & korrigeringar",
          description: "Spårbara justeringar utan överskrivning.",
          badge: "API-anslutning krävs",
        },
      ]}
    />
  );
}
