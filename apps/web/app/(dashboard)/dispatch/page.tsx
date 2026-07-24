import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Automatiserad tilldelning"
      title="Dispatch"
      description="Kvalificera resurser med hårda krav, ranka förklarbart och tilldela transaktionssäkert."
      primaryAction="Starta dispatch"
      items={[
        {
          title: "Pågående körningar",
          description: "Broadcast, sekventiell och vågbaserad dispatch.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Erbjudanden",
          description:
            "Aktiva erbjudanden med nedräkning och idempotent acceptans.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Eskaleringar",
          description: "Utökad radie, externa åkerier eller manuell hantering.",
          badge: "API-anslutning krävs",
        },
      ]}
    />
  );
}
