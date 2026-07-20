import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Privat nätverk"
      title="Åkerier"
      description="Hantera godkända transportörer, avtal, geografier, SLA och prestation."
      primaryAction="Bjud in åkeri"
      items={[
        {"title": "Godkända åkerier", "description": "Privata leverantörsnätverk per tenant.", "badge": "18 aktiva"},
        {"title": "Avtal", "description": "Pris- och kapacitetsvillkor med giltighetsperiod.", "badge": "24 versioner"},
        {"title": "Prestation", "description": "Punktlighet, acceptansgrad och avvikelsehistorik.", "badge": "96,1% SLA"}
      ]}
    />
  );
}
