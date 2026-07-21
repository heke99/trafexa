import { Suspense } from "react";
import { LoginForm } from "./login-form";

function LoginFallback() {
  return (
    <main className="auth-shell" aria-busy="true">
      <section className="auth-copy">
        <div className="brand">
          <span className="brand-mark">T</span>Trafexa
        </div>
        <div className="eyebrow">Transport automation</div>
        <h1>Från order till leveransbevis utan dubbelarbete.</h1>
      </section>
      <section className="auth-card">
        <div className="meta">Laddar säker inloggning…</div>
      </section>
    </main>
  );
}

export default function LoginPage() {
  return (
    <Suspense fallback={<LoginFallback />}>
      <LoginForm />
    </Suspense>
  );
}
