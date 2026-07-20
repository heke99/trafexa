import { ArrowUpRight, Clock3, PackageCheck, RadioTower, Truck } from "lucide-react";

const transports = [
  { id: "TRX-10428", route: "Malmö → Helsingborg", driver: "Sara Lind", status: "På väg", eta: "18:42" },
  { id: "TRX-10427", route: "Lund → Göteborg", driver: "Nordfrakt AB", status: "Lastning", eta: "21:10" },
  { id: "TRX-10426", route: "Stockholm → Uppsala", driver: "Amir Nordin", status: "Tilldelad", eta: "19:05" },
  { id: "TRX-10425", route: "Västerås → Örebro", driver: "—", status: "Dispatch", eta: "—" }
];

export default function ControlCenterPage() {
  return (
    <>
      <div className="header-row">
        <div><div className="eyebrow">Realtidskontroll</div><h1>Kontrollcenter</h1><p className="subtitle">Följ order, dispatch, förare, avvikelser och leveransbevis i ett gemensamt operativt flöde.</p></div>
        <div className="actions"><button className="btn">Importera order</button><button className="btn primary">Ny transport</button></div>
      </div>
      <section className="grid kpis">
        <div className="card"><Truck size={18} /><div className="kpi-value">38</div><div className="kpi-label">Aktiva transporter</div><div className="trend">+8 sedan kl. 08</div></div>
        <div className="card"><RadioTower size={18} /><div className="kpi-value">82%</div><div className="kpi-label">No-touch transport rate</div><div className="trend">+6,4 procentenheter</div></div>
        <div className="card"><Clock3 size={18} /><div className="kpi-value">1m 18s</div><div className="kpi-label">Median till tilldelning</div><div className="trend">31 sekunder snabbare</div></div>
        <div className="card"><PackageCheck size={18} /><div className="kpi-value">97,4%</div><div className="kpi-label">Digitala leveransbevis</div><div className="trend">Inom pilotmål</div></div>
      </section>
      <section className="grid two">
        <div className="card map-placeholder">
          <span className="map-pin" style={{ left: "26%", top: "42%" }} />
          <span className="map-pin" style={{ left: "54%", top: "24%" }} />
          <span className="map-pin" style={{ left: "70%", top: "58%" }} />
          <div className="map-caption"><strong>Livekarta</strong><div className="meta">Kartadapter ej ansluten i lokal miljö</div></div>
        </div>
        <div className="card"><div className="card-title"><h2>Behöver åtgärd</h2><span className="pill warning">4 öppna</span></div><div className="list">
          <div className="list-item"><div><strong>TRX-10425</strong><div className="meta">Ingen kandidat inom 25 km</div></div><ArrowUpRight size={16} /></div>
          <div className="list-item"><div><strong>TRX-10413</strong><div className="meta">POD saknas efter leverans</div></div><ArrowUpRight size={16} /></div>
          <div className="list-item"><div><strong>Fordon DX-212</strong><div className="meta">ADR-intyg löper ut om 14 dagar</div></div><ArrowUpRight size={16} /></div>
          <div className="list-item"><div><strong>Visma-adapter</strong><div className="meta">3 exporter väntar på retry</div></div><ArrowUpRight size={16} /></div>
        </div></div>
      </section>
      <section className="card" style={{ marginTop: 16 }}>
        <div className="card-title"><h2>Pågående transporter</h2><button className="btn">Visa alla</button></div>
        <div style={{ overflowX: "auto" }}><table className="table"><thead><tr><th>Transport</th><th>Rutt</th><th>Resurs</th><th>Status</th><th>ETA</th></tr></thead><tbody>
          {transports.map((item) => <tr key={item.id}><td><strong>{item.id}</strong></td><td>{item.route}</td><td>{item.driver}</td><td><span className={item.status === "Dispatch" ? "pill warning" : "pill"}>{item.status}</span></td><td>{item.eta}</td></tr>)}
        </tbody></table></div>
      </section>
    </>
  );
}
