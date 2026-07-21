import { redirect } from "next/navigation";
import { createServerSupabase } from "./supabase-server";
import { createServiceClient } from "./supabase";

export interface DashboardContext {
  userId: string;
  organization: {
    id: string;
    legal_name: string;
    display_name: string;
    timezone: string;
    currency_code: string;
  };
  summary: {
    active_transports: number;
    dispatching: number;
    completed_today: number;
    pod_rate: number;
    open_webhook_failures: number;
    recent_transports: Array<{
      id: string;
      order_number: string;
      transport_type: string;
      status: string;
      created_at: string;
    }>;
  };
}
export async function loadDashboardContext(): Promise<DashboardContext> {
  const browser = await createServerSupabase();
  const {
    data: { user },
  } = await browser.auth.getUser();
  if (!user) redirect("/login");
  const service = createServiceClient();
  const { data: workspaceResult, error: workspaceError } = await service
    .schema("api")
    .rpc("list_user_organizations", { p_actor_user_id: user.id });
  if (workspaceError) throw new Error("workspace_lookup_failed");
  const workspaces =
    (workspaceResult as { data?: DashboardContext["organization"][] } | null)
      ?.data ?? [];
  const organization = workspaces[0];
  if (!organization) redirect("/onboarding");
  const { data: summary, error: summaryError } = await service
    .schema("api")
    .rpc("dashboard_summary", {
      p_organization_id: organization.id,
      p_actor_user_id: user.id,
    });
  if (summaryError) throw new Error("dashboard_summary_failed");
  return {
    userId: user.id,
    organization,
    summary: summary as DashboardContext["summary"],
  };
}
