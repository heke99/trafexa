import { ModulePage } from "../../../components/module-page";

export default function Page() {
  return (
    <ModulePage
      eyebrow="Privat nätverk"
      title="Åkerier"
      description="Hantera godkända transportörer, avtal, geografier, SLA och prestation."
      primaryAction="Bjud in åkeri"
      items={[
        {
          title: "Godkända åkerier",
          description: "Privata leverantörsnätverk per tenant.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Avtal",
          description: "Pris- och kapacitetsvillkor med giltighetsperiod.",
          badge: "API-anslutning krävs",
        },
        {
          title: "Prestation",
          description: "Punktlighet, acceptansgrad och avvikelsehistorik.",
          badge: "API-anslutning krävs",
        },
      ]}
    />
  );
}
