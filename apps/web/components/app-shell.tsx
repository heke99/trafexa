import Link from "next/link";
import {
  Activity,
  Boxes,
  Building2,
  CircleDollarSign,
  FileText,
  Gauge,
  Network,
  Route,
  Settings,
  Truck,
  UsersRound,
  Workflow,
} from "lucide-react";

const navigation = [
  { label: "Översikt", href: "/control-center", icon: Gauge },
  { label: "Transporter", href: "/transports", icon: Route },
  { label: "Dispatch", href: "/dispatch", icon: Workflow },
  { label: "Fordon & förare", href: "/fleet", icon: Truck },
  { label: "Åkerier", href: "/carriers", icon: Building2 },
  { label: "Kunder", href: "/customers", icon: UsersRound },
  { label: "Dokument", href: "/documents", icon: FileText },
  { label: "Ekonomi", href: "/billing", icon: CircleDollarSign },
  { label: "Integrationer", href: "/integrations", icon: Network },
  { label: "Inställningar", href: "/settings", icon: Settings },
];

export function AppShell({
  children,
  organization,
}: {
  children: React.ReactNode;
  organization: {
    display_name: string;
    timezone: string;
    currency_code: string;
  };
}) {
  return (
    <div className="shell">
      <aside className="sidebar">
        <div className="brand">
          <span className="brand-mark">
            <Boxes size={18} />
          </span>
          Trafexa
        </div>
        <div className="nav-group">
          <div className="nav-label">Transportdrift</div>
          {navigation.slice(0, 6).map(({ label, href, icon: Icon }) => (
            <Link className="nav-link" href={href} key={href}>
              <Icon size={17} />
              {label}
            </Link>
          ))}
        </div>
        <div className="nav-group">
          <div className="nav-label">Plattform</div>
          {navigation.slice(6).map(({ label, href, icon: Icon }) => (
            <Link className="nav-link" href={href} key={href}>
              <Icon size={17} />
              {label}
            </Link>
          ))}
        </div>
      </aside>
      <main className="main">
        <header className="topbar">
          <div>
            <strong>{organization.display_name}</strong>
            <div className="meta">
              {organization.timezone} · {organization.currency_code}
            </div>
          </div>
          <div className="pill">
            <Activity size={13} /> Status verifieras via readiness
          </div>
        </header>
        <div className="content">{children}</div>
      </main>
    </div>
  );
}
