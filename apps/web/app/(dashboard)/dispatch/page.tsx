import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Automatiserad tilldelning"
      title="Dispatch"
      description="Kvalificera resurser med hårda krav, ranka förklarbart och tilldela transaktionssäkert."
      primaryAction="Starta dispatch"
      items={[
        {"title": "Pågående körningar", "description": "Broadcast, sekventiell och vågbaserad dispatch.", "badge": "6 körningar"},
        {"title": "Erbjudanden", "description": "Aktiva erbjudanden med nedräkning och idempotent acceptans.", "badge": "19 aktiva"},
        {"title": "Eskaleringar", "description": "Utökad radie, externa åkerier eller manuell hantering.", "badge": "2 väntar"}
      ]}
    />
  );
}
