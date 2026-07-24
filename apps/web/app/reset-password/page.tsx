"use client";

import { FormEvent, useState } from "react";
import { useRouter } from "next/navigation";
import { createBrowserSupabase } from "../../lib/supabase-browser";

export default function ResetPasswordPage() {
  const router = useRouter();
  const [password, setPassword] = useState("");
  const [confirmation, setConfirmation] = useState("");
  const [message, setMessage] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (password !== confirmation) { setMessage("Lösenorden är inte identiska."); return; }
    setLoading(true);
    setMessage(null);
    const { error } = await createBrowserSupabase().auth.updateUser({ password });
    setLoading(false);
    if (error) { setMessage(error.message); return; }
    router.replace("/control-center");
    router.refresh();
  }
  return (
    <main className="auth-shell">
      <section className="auth-copy"><div className="brand"><span className="brand-mark">T</span>Trafexa</div><h1>Välj ett nytt lösenord.</h1></section>
      <section className="auth-card">
        <form className="form-stack" onSubmit={submit}>
          <label>Nytt lösenord<input type="password" minLength={8} value={password} onChange={(event) => setPassword(event.target.value)} required /></label>
          <label>Upprepa lösenord<input type="password" minLength={8} value={confirmation} onChange={(event) => setConfirmation(event.target.value)} required /></label>
          {message ? <div className="form-error" role="alert">{message}</div> : null}
          <button className="btn primary" disabled={loading}>{loading ? "Sparar…" : "Spara nytt lösenord"}</button>
        </form>
      </section>
    </main>
  );
}
