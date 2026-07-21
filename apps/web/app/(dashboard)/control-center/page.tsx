import { Clock3, PackageCheck, RadioTower, Truck } from "lucide-react";
import { loadDashboardContext } from "../../../lib/dashboard-data";
export default async function ControlCenterPage() {
  const { summary } = await loadDashboardContext();
  return (
    <>
      <div className="header-row">
        <div>
          <div className="eyebrow">Realtidskontroll</div>
          <h1>Kontrollcenter</h1>
          <p className="subtitle">
            Alla värden hämtas från den aktiva tenantens databas.
          </p>
        </div>
      </div>
      <section className="grid kpis">
        <div className="card">
          <Truck size={18} />
          <div className="kpi-value">{summary.active_transports}</div>
          <div className="kpi-label">Aktiva transporter</div>
        </div>
        <div className="card">
          <RadioTower size={18} />
          <div className="kpi-value">{summary.dispatching}</div>
          <div className="kpi-label">Pågående dispatch</div>
        </div>
        <div className="card">
          <Clock3 size={18} />
          <div className="kpi-value">{summary.completed_today}</div>
          <div className="kpi-label">Slutförda idag</div>
        </div>
        <div className="card">
          <PackageCheck size={18} />
          <div className="kpi-value">{summary.pod_rate}%</div>
          <div className="kpi-label">POD-grad, 30 dagar</div>
        </div>
      </section>
      <section className="card" style={{ marginTop: 16 }}>
        <div className="card-title">
          <h2>Senaste transporter</h2>
          <span
            className={summary.open_webhook_failures ? "pill warning" : "pill"}
          >
            {summary.open_webhook_failures} webhookfel
          </span>
        </div>
        <div style={{ overflowX: "auto" }}>
          <table className="table">
            <thead>
              <tr>
                <th>Transport</th>
                <th>Typ</th>
                <th>Status</th>
                <th>Skapad</th>
              </tr>
            </thead>
            <tbody>
              {summary.recent_transports.map((item) => (
                <tr key={item.id}>
                  <td>
                    <strong>{item.order_number}</strong>
                  </td>
                  <td>{item.transport_type}</td>
                  <td>
                    <span className="pill">{item.status}</span>
                  </td>
                  <td>
                    {new Intl.DateTimeFormat("sv-SE", {
                      dateStyle: "short",
                      timeStyle: "short",
                    }).format(new Date(item.created_at))}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {summary.recent_transports.length === 0 ? (
            <p className="meta">Inga transporter har skapats ännu.</p>
          ) : null}
        </div>
      </section>
    </>
  );
}
