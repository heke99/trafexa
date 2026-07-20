import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Tenantkonfiguration"
      title="Inställningar"
      description="Styr språk, region, workflows, dispatchpolicy, behörigheter och aktiverade moduler."
      primaryAction="Bjud in användare"
      items={[
        {"title": "Organisation", "description": "Region, tidszon, valuta och måttenheter.", "badge": "sv-SE"},
        {"title": "Roller & behörigheter", "description": "Databasdriven RBAC ovanpå RLS.", "badge": "16 roller"},
        {"title": "Workflowversioner", "description": "Publicerade versioner låses per transport.", "badge": "5 aktiva"}
      ]}
    />
  );
}
