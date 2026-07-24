import { NextResponse } from "next/server";
import { safeInternalPath } from "../../../lib/safe-redirect";
import { createServerSupabase } from "../../../lib/supabase-server";

export async function GET(request: Request) {
  const url = new URL(request.url);
  const code = url.searchParams.get("code");
  const next = safeInternalPath(
    url.searchParams.get("next"),
    "/onboarding",
    "callback",
  );
  if (!code) {
    const failed = new URL("/login", url.origin);
    failed.searchParams.set("error", "auth_callback_code_missing");
    return NextResponse.redirect(failed);
  }
  const supabase = await createServerSupabase();
  const { error } = await supabase.auth.exchangeCodeForSession(code);
  if (error) {
    const failed = new URL("/login", url.origin);
    failed.searchParams.set("error", "auth_callback_failed");
    return NextResponse.redirect(failed);
  }
  return NextResponse.redirect(new URL(next, url.origin));
}
