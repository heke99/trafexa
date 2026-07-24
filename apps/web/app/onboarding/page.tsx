"use client";

import { FormEvent, useCallback, useEffect, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { createBrowserSupabase } from "../../lib/supabase-browser";

type StepKey = "company" | "locale_region" | "operations" | "workflows" | "dispatch" | "integrations" | "communications" | "resources" | "activation_test";
type Step = { step_key: StepKey; step_order: number; status: "incomplete" | "complete" | "blocked"; payload: Record<string, unknown> };
const labels: Record<StepKey, string> = { company: "1. Företag", locale_region: "2. Språk och region", operations: "3. Verksamhet", workflows: "4. Arbetsflöden", dispatch: "5. Dispatch", integrations: "6. Integrationer", communications: "7. Kommunikation", resources: "8. Personal och resurser", activation_test: "9. Test och aktivering" };
const requirements: Partial<Record<StepKey, string[]>> = {
  workflows: ["Publicera minst en workflowversion i Inställningar."],
  dispatch: ["Publicera minst en dispatchpolicy."],
  integrations: ["Skapa en aktiv API-nyckel eller verifierad webhookkanal."],
  communications: ["Skapa minst en aktiv notifieringsmall."],
  resources: ["Skapa aktiv förare och fordon.", "Bind dem i ett aktivt arbetspass."],
  activation_test: ["Kör en syntetisk transport genom hela canonical flödet.", "Transporten måste ha verifierad POD och status completed."],
};

export default function OnboardingPage() {
  const router = useRouter();
  const [token, setToken] = useState<string | null>(null);
  const [organizationId, setOrganizationId] = useState<string | null>(null);
  const [steps, setSteps] = useState<Step[]>([]);
  const [legalName, setLegalName] = useState("");
  const [tradingName, setTradingName] = useState("");
  const [registrationNumber, setRegistrationNumber] = useState("");
  const [locale, setLocale] = useState("sv-SE");
  const [timezone, setTimezone] = useState("Europe/Stockholm");
  const [currency, setCurrency] = useState("SEK");
  const [unitName, setUnitName] = useState("");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const api = useCallback(async (path: string, init: RequestInit = {}, org = organizationId) => {
    if (!token) throw new Error("authentication_required");
    const headers = new Headers(init.headers);
    headers.set("authorization", `Bearer ${token}`);
    if (init.body) headers.set("content-type", "application/json");
    if (org) headers.set("x-organization-id", org);
    const response = await fetch(path, { ...init, headers });
    const body = await response.json().catch(() => null);
    if (!response.ok) throw new Error(body?.error?.code ?? "request_failed");
    return body;
  }, [organizationId, token]);

  const loadSteps = useCallback(async (org: string) => {
    const result = await api("/api/v1/onboarding/steps", {}, org);
    setSteps((result.steps ?? []).sort((a: Step, b: Step) => a.step_order - b.step_order));
  }, [api]);

  useEffect(() => {
    void (async () => {
      const supabase = createBrowserSupabase();
      const { data: { session } } = await supabase.auth.getSession();
      if (!session) { router.replace("/login"); return; }
      setToken(session.access_token);
      const response = await fetch("/api/v1/me/workspaces", { headers: { authorization: `Bearer ${session.access_token}` } });
      const result = await response.json().catch(() => null);
      const org = result?.data?.[0]?.id as string | undefined;
      if (org) {
        setOrganizationId(org);
        const stepResponse = await fetch("/api/v1/onboarding/steps", { headers: { authorization: `Bearer ${session.access_token}`, "x-organization-id": org } });
        const stepData = await stepResponse.json().catch(() => null);
        setSteps((stepData?.steps ?? []).sort((a: Step, b: Step) => a.step_order - b.step_order));
      }
      setLoading(false);
    })();
  }, [router]);

  const current = useMemo(() => steps.find((step) => step.status !== "complete") ?? null, [steps]);

  async function createCompany(event: FormEvent) {
    event.preventDefault();
    setError(null); setLoading(true);
    try {
      const result = await api("/api/v1/onboarding", { method: "POST", body: JSON.stringify({ legalName, tradingName, registrationNumber, countryCode: "SE", locale, timezone, currencyCode: currency }) }, null);
      const org = result.organization_id as string;
      setOrganizationId(org);
      await api("/api/v1/onboarding/steps", { method: "POST", body: JSON.stringify({ stepKey: "company", payload: {}, complete: true }) }, org);
      await loadSteps(org);
    } catch (cause) { setError(cause instanceof Error ? cause.message : "onboarding_failed"); } finally { setLoading(false); }
  }

  async function verifyCurrent() {
    if (!current || !organizationId) return;
    setError(null); setLoading(true);
    const payload = current.step_key === "locale_region" ? { locale, timezone, currency } : current.step_key === "operations" ? { unitName } : {};
    try {
      const result = await api("/api/v1/onboarding/steps", { method: "POST", body: JSON.stringify({ stepKey: current.step_key, payload, complete: true }) });
      if (!result.complete) setError(`Steget är blockerat: ${(result.blockers ?? []).join(", ")}`);
      await loadSteps(organizationId);
    } catch (cause) { setError(cause instanceof Error ? cause.message : "step_failed"); } finally { setLoading(false); }
  }

  async function activate() {
    setLoading(true); setError(null);
    try {
      const result = await api("/api/v1/onboarding/activate", { method: "POST", body: "{}" });
      if (!result.active) { setError(`Aktivering blockerad: ${(result.readiness?.blockers ?? [result.reason]).join(", ")}`); setLoading(false); return; }
      router.replace("/control-center"); router.refresh();
    } catch (cause) { setError(cause instanceof Error ? cause.message : "activation_failed"); setLoading(false); }
  }

  if (loading && !token) return <main className="auth-shell"><section className="auth-card">Laddar säker onboarding…</section></main>;
  if (!organizationId) return (
    <main className="auth-shell">
      <section className="auth-copy"><div className="brand"><span className="brand-mark">T</span>Trafexa</div><div className="eyebrow">Steg 1 av 9</div><h1>Skapa företagets transportarbetsyta.</h1><p className="subtitle">Ägarrollen och arbetsytan skapas transaktionellt.</p></section>
      <section className="auth-card"><h2>Företag</h2><form onSubmit={createCompany} className="form-stack">
        <label>Juridiskt namn<input value={legalName} onChange={(event) => setLegalName(event.target.value)} required /></label>
        <label>Handelsnamn<input value={tradingName} onChange={(event) => setTradingName(event.target.value)} /></label>
        <label>Organisationsnummer<input value={registrationNumber} onChange={(event) => setRegistrationNumber(event.target.value)} /></label>
        {error ? <div className="form-error" role="alert">{error}</div> : null}<button className="btn primary" disabled={loading}>Skapa arbetsyta</button>
      </form></section>
    </main>
  );
  const complete = steps.length === 9 && steps.every((step) => step.status === "complete");
  return (
    <main className="auth-shell">
      <section className="auth-copy"><div className="brand"><span className="brand-mark">T</span>Trafexa</div><div className="eyebrow">Produktionsreadiness</div><h1>Nio verifierade steg innan aktivering.</h1><div className="form-stack">{steps.map((step) => <div key={step.step_key} className="summary-row"><span>{labels[step.step_key]}</span><strong>{step.status === "complete" ? "Klar" : step.status === "blocked" ? "Blockerad" : "Återstår"}</strong></div>)}</div></section>
      <section className="auth-card">
        {current ? <>
          <div><div className="eyebrow">{labels[current.step_key]}</div><h2>Canonical kontroll</h2><p className="meta">Steget blir endast klart när servern kan verifiera de verkliga resurserna.</p></div>
          {current.step_key === "locale_region" ? <div className="form-stack"><label>Språk<input value={locale} onChange={(event) => setLocale(event.target.value)} /></label><label>Tidszon<input value={timezone} onChange={(event) => setTimezone(event.target.value)} /></label><label>Valuta<input value={currency} maxLength={3} onChange={(event) => setCurrency(event.target.value.toUpperCase())} /></label></div> : null}
          {current.step_key === "operations" ? <div className="form-stack"><label>Första depå eller terminal<input value={unitName} onChange={(event) => setUnitName(event.target.value)} placeholder="Exempel: Linköping depå" /></label></div> : null}
          {requirements[current.step_key] ? <ul>{requirements[current.step_key]!.map((item) => <li key={item} className="meta">{item}</li>)}</ul> : null}
          <button className="btn primary" onClick={verifyCurrent} disabled={loading}>{loading ? "Kontrollerar…" : "Spara och kontrollera steg"}</button>
        </> : <>
          <h2>Alla onboardingsteg är verifierade</h2><p className="meta">Aktivering kör dessutom en full server-side readinesskontroll.</p><button className="btn primary" onClick={activate} disabled={loading || !complete}>Aktivera produktion</button>
        </>}
        {error ? <div className="form-error" role="alert">{error}</div> : null}
      </section>
    </main>
  );
}
