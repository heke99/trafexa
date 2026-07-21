interface ModulePageProps {
  eyebrow: string;
  title: string;
  description: string;
  primaryAction: string;
  items: Array<{ title: string; description: string; badge: string }>;
}

export function ModulePage({
  eyebrow,
  title,
  description,
  primaryAction,
  items,
}: ModulePageProps) {
  return (
    <>
      <div className="header-row">
        <div>
          <div className="eyebrow">{eyebrow}</div>
          <h1>{title}</h1>
          <p className="subtitle">{description}</p>
        </div>
        <div className="actions">
          <button className="btn">Exportera</button>
          <button className="btn primary">{primaryAction}</button>
        </div>
      </div>
      <section className="card">
        <div className="card-title">
          <h2>Översikt</h2>
          <span className="pill neutral">Trafexa core</span>
        </div>
        <div className="list">
          {items.map((item) => (
            <div className="list-item" key={item.title}>
              <div>
                <strong>{item.title}</strong>
                <div className="meta">{item.description}</div>
              </div>
              <span className="pill">{item.badge}</span>
            </div>
          ))}
        </div>
      </section>
    </>
  );
}
