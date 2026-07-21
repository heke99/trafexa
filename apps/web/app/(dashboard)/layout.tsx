export const dynamic = "force-dynamic";
import { AppShell } from "../../components/app-shell";
import { loadDashboardContext } from "../../lib/dashboard-data";
export default async function DashboardLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const context = await loadDashboardContext();
  return <AppShell organization={context.organization}>{children}</AppShell>;
}
