"use client";

import { FormEvent, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { createBrowserSupabase } from "../../lib/supabase-browser";
import { safeInternalPath } from "../../lib/safe-redirect";

type Mode = "login" | "signup" | "forgot";
const TERMS_VERSION = "2026-07-24";
const PRIVACY_VERSION = "2026-07-24";

export function LoginForm() {
  const router = useRouter();
  const search = useSearchParams();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [mode, setMode] = useState<Mode>("login");
  const [acceptedLegal, setAcceptedLegal] = useState(false);
  const [error, setError] = useState<string | null>(
    search.get("error") === "auth_callback_failed"
      ? "Verifieringslänken kunde inte användas. Begär en ny länk eller logga in igen."
      : null,
  );
  const [loading, setLoading] = useState(false);

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    setLoading(true);
    setError(null);
    const supabase = createBrowserSupabase();
    try {
      if (mode === "forgot") {
        const { error: resetError } = await supabase.auth.resetPasswordForEmail(email, {
          redirectTo: `${window.location.origin}/auth/callback?next=/reset-password`,
        });
        if (resetError) throw resetError;
        setError("En återställningslänk har skickats om adressen finns registrerad.");
        return;
      }
      if (mode === "signup") {
        if (!acceptedLegal) {
          setError("Du måste godkänna villkoren och integritetspolicyn.");
          return;
        }
        const acceptedAt = new Date().toISOString();
        const { data, error: signupError } = await supabase.auth.signUp({
          email,
          password,
          options: {
            emailRedirectTo: `${window.location.origin}/auth/callback?next=/onboarding`,
            data: {
              terms_version: TERMS_VERSION,
              privacy_version: PRIVACY_VERSION,
              legal_accepted_at: acceptedAt,
            },
          },
        });
        if (signupError) throw signupError;
        if (data.session) {
          router.replace("/onboarding");
          router.refresh();
        } else {
          setError("Kontot är skapat. Bekräfta länken i din e-post innan du loggar in.");
          setMode("login");
        }
      } else {
        const { error: loginError } = await supabase.auth.signInWithPassword({ email, password });
        if (loginError) throw loginError;
        router.replace(safeInternalPath(search.get("next"), "/control-center", "app"));
        router.refresh();
      }
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "Begäran kunde inte genomföras.");
    } finally {
      setLoading(false);
    }
  }

  return (
    <main className="auth-shell">
      <section className="auth-copy">
        <div className="brand"><span className="brand-mark">T</span>Trafexa</div>
        <div className="eyebrow">Transport automation</div>
        <h1>Från order till leveransbevis utan dubbelarbete.</h1>
        <p className="subtitle">Ett gemensamt kontrollcenter för transportorder, realtidsdispatch, förare, åkerier, GPS, dokument och ekonomisk återrapportering.</p>
      </section>
      <section className="auth-card">
        <div>
          <div className="eyebrow">Säker åtkomst</div>
          <h2>{mode === "login" ? "Logga in" : mode === "signup" ? "Skapa konto" : "Återställ lösenord"}</h2>
          <p className="meta">Använd din arbetsmejl. Enterprise SSO ansluts per tenant.</p>
        </div>
        <form onSubmit={submit} className="form-stack">
          <label>E-post<input type="email" value={email} onChange={(event) => setEmail(event.target.value)} autoComplete="email" required /></label>
          {mode !== "forgot" ? (
            <label>Lösenord<input type="password" value={password} onChange={(event) => setPassword(event.target.value)} autoComplete={mode === "login" ? "current-password" : "new-password"} minLength={8} required /></label>
          ) : null}
          {mode === "signup" ? (
            <label className="legal-check"><input type="checkbox" checked={acceptedLegal} onChange={(event) => setAcceptedLegal(event.target.checked)} required />Jag godkänner användarvillkoren och integritetspolicyn.</label>
          ) : null}
          {error ? <div className="form-error" role="alert">{error}</div> : null}
          <button className="btn primary" disabled={loading}>
            {loading ? "Bearbetar…" : mode === "login" ? "Logga in" : mode === "signup" ? "Skapa konto" : "Skicka återställningslänk"}
          </button>
        </form>
        {mode === "login" ? (
          <button className="text-button" type="button" onClick={() => { setError(null); setMode("forgot"); }}>Glömt lösenord?</button>
        ) : null}
        <button className="text-button" type="button" onClick={() => { setError(null); setMode(mode === "signup" ? "login" : mode === "forgot" ? "login" : "signup"); }}>
          {mode === "login" ? "Nytt företag? Skapa konto" : "Tillbaka till inloggning"}
        </button>
      </section>
    </main>
  );
}
