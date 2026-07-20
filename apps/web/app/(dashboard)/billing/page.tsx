import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Ekonomiskt underlag"
      title="Ekonomi"
      description="Separera kunddebitering och transportörsavräkning med versionslåsta prisavtal."
      primaryAction="Skapa prisavtal"
      items={[
        {"title": "Fakturaunderlag", "description": "Klara charge lines efter genomförd transport.", "badge": "42 redo"},
        {"title": "Avräkningar", "description": "Underlag till åkerier och förare.", "badge": "18 väntar"},
        {"title": "Tvister & korrigeringar", "description": "Spårbara justeringar utan överskrivning.", "badge": "2 öppna"}
      ]}
    />
  );
}
