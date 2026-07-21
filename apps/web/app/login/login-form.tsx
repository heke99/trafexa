"use client";

import { FormEvent, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { createBrowserSupabase } from "../../lib/supabase-browser";

export function LoginForm() {
  const router = useRouter();
  const search = useSearchParams();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [mode, setMode] = useState<"login" | "signup">("login");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setLoading(true);
    setError(null);

    const supabase = createBrowserSupabase();

    try {
      if (mode === "signup") {
        const { data, error: signupError } = await supabase.auth.signUp({
          email,
          password,
          options: {
            emailRedirectTo: `${window.location.origin}/auth/callback?next=/onboarding`,
          },
        });

        if (signupError) throw signupError;

        if (data.session) {
          router.replace("/onboarding");
          router.refresh();
        } else {
          setError(
            "Kontot är skapat. Bekräfta länken i din e-post innan du loggar in.",
          );
          setMode("login");
        }
      } else {
        const { error: loginError } = await supabase.auth.signInWithPassword({
          email,
          password,
        });
        if (loginError) throw loginError;

        const nextPath = search.get("next");
        router.replace(
          nextPath?.startsWith("/") && !nextPath.startsWith("//")
            ? nextPath
            : "/control-center",
        );
        router.refresh();
      }
    } catch (cause) {
      setError(
        cause instanceof Error
          ? cause.message
          : "Inloggningen kunde inte genomföras.",
      );
    } finally {
      setLoading(false);
    }
  }

  return (
    <main className="auth-shell">
      <section className="auth-copy">
        <div className="brand">
          <span className="brand-mark">T</span>Trafexa
        </div>
        <div className="eyebrow">Transport automation</div>
        <h1>Från order till leveransbevis utan dubbelarbete.</h1>
        <p className="subtitle">
          Ett gemensamt kontrollcenter för transportorder, realtidsdispatch,
          förare, åkerier, GPS, dokument och ekonomisk återrapportering.
        </p>
      </section>
      <section className="auth-card">
        <div>
          <div className="eyebrow">Säker åtkomst</div>
          <h2>{mode === "login" ? "Logga in" : "Skapa konto"}</h2>
          <p className="meta">
            Använd din arbetsmejl. Enterprise SSO ansluts per tenant.
          </p>
        </div>
        <form onSubmit={submit} className="form-stack">
          <label>
            E-post
            <input
              type="email"
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              autoComplete="email"
              required
            />
          </label>
          <label>
            Lösenord
            <input
              type="password"
              value={password}
              onChange={(event) => setPassword(event.target.value)}
              autoComplete={
                mode === "login" ? "current-password" : "new-password"
              }
              minLength={8}
              required
            />
          </label>
          {error ? (
            <div className="form-error" role="alert">
              {error}
            </div>
          ) : null}
          <button className="btn primary" disabled={loading}>
            {loading
              ? "Bearbetar…"
              : mode === "login"
                ? "Logga in"
                : "Skapa konto"}
          </button>
        </form>
        <button
          className="text-button"
          type="button"
          onClick={() => {
            setError(null);
            setMode(mode === "login" ? "signup" : "login");
          }}
        >
          {mode === "login"
            ? "Nytt företag? Skapa konto"
            : "Har du redan konto? Logga in"}
        </button>
      </section>
    </main>
  );
}
