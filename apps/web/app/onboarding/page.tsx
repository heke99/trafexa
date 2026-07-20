"use client";

import { FormEvent, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { createBrowserSupabase } from "../../lib/supabase-browser";

export default function OnboardingPage() {
  const router = useRouter();
  const [legalName, setLegalName] = useState("");
  const [tradingName, setTradingName] = useState("");
  const [registrationNumber, setRegistrationNumber] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const supabase = createBrowserSupabase();
    void supabase.schema("app").from("organization_members").select("id").limit(1).then(({ data }) => {
      if (data && data.length > 0) router.replace("/control-center");
    });
  }, [router]);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setLoading(true);
    setError(null);
    const supabase = createBrowserSupabase();
    const { error: bootstrapError } = await supabase.schema("app").rpc("bootstrap_organization", {
      p_legal_name: legalName,
      p_trading_name: tradingName,
      p_registration_number: registrationNumber,
      p_country_code: "SE",
      p_locale: "sv-SE",
      p_timezone: "Europe/Stockholm",
      p_currency_code: "SEK"
    });
    if (bootstrapError) {
      setError(bootstrapError.message);
      setLoading(false);
      return;
    }
    router.replace("/control-center");
  }

  return (
    <main className="auth-shell">
      <section className="auth-copy"><div className="brand"><span className="brand-mark">T</span>Trafexa</div><div className="eyebrow">Steg 1 av 9</div><h1>Skapa företagets transportarbetsyta.</h1><p className="subtitle">Grundinställningarna blir tenantens säkra gräns. Språk, region, workflows, dispatch och integrationer kan sedan konfigureras utan separata kodbaser.</p></section>
      <section className="auth-card"><div><div className="eyebrow">Företag</div><h2>Organisationsuppgifter</h2></div><form onSubmit={submit} className="form-stack">
        <label>Juridiskt namn<input value={legalName} onChange={(event) => setLegalName(event.target.value)} required /></label>
        <label>Handelsnamn<input value={tradingName} onChange={(event) => setTradingName(event.target.value)} /></label>
        <label>Organisationsnummer<input value={registrationNumber} onChange={(event) => setRegistrationNumber(event.target.value)} /></label>
        {error ? <div className="form-error">{error}</div> : null}
        <button className="btn primary" disabled={loading}>{loading ? "Skapar arbetsyta…" : "Skapa Trafexa-arbetsyta"}</button>
      </form></section>
    </main>
  );
}
