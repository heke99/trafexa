import { createClient } from "@supabase/supabase-js";

function required(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`missing_environment_variable:${name}`);
  return value;
}

export function createUserClient(authorization: string | null) {
  const options = authorization
    ? {
        global: { headers: { Authorization: authorization } },
        auth: {
          persistSession: false as const,
          autoRefreshToken: false as const,
        },
      }
    : {
        auth: {
          persistSession: false as const,
          autoRefreshToken: false as const,
        },
      };
  return createClient(
    required("NEXT_PUBLIC_SUPABASE_URL"),
    required("NEXT_PUBLIC_SUPABASE_ANON_KEY"),
    options,
  );
}

export function createServiceClient() {
  return createClient(
    required("NEXT_PUBLIC_SUPABASE_URL"),
    required("SUPABASE_SERVICE_ROLE_KEY"),
    {
      auth: { persistSession: false, autoRefreshToken: false },
    },
  );
}
