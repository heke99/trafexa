import { createClient } from "jsr:@supabase/supabase-js@2";

export function serviceClient() {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) throw new Error("missing_supabase_service_environment");
  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}
