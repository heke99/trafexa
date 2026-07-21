"use client";
import { FormEvent, useEffect, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { createBrowserSupabase } from "../../lib/supabase-browser";

type StepKey =
  | "company"
  | "locale_region"
  | "operations"
  | "workflows"
  | "dispatch"
  | "integrations"
  | "communications"
  | "resources"
  | "activation_test";
type Step = {
  step_key: StepKey;
  status: "incomplete" | "complete" | "blocked";
  payload: Record<string, unknown>;
};
const labels: Record<StepKey, string> = {
  company: "1. Företag",
  locale_region: "2. Språk och region",
  operations: "3. Verksamhet",
  workflows: "4. Arbetsflöden",
  dispatch: "5. Dispatch",
  integrations: "6. Integrationer",
  communications: "7. Kommunikation",
  resources: "8. Personal och resurser",
  activation_test: "9. Test och aktivering",
};
const defaults: Record<StepKey, Record<string, unknown>> = {
  company: {},
  locale_region: {
    locale: "sv-SE",
    timezone: "Europe/Stockholm",
    currency: "SEK",
    measurementSystem: "metric",
  },
  operations: {
    transportTypes: ["general_freight"],
    ownDrivers: true,
    externalCarriers: false,
  },
  workflows: {
    podRequired: true,
    photoRequired: true,
    signatureRequired: false,
  },
  dispatch: { strategy: "wave_broadcast", acceptanceSeconds: 60, radiusKm: 25 },
  integrations: { restApi: true, webhooks: true },
  communications: { email: true, push: true, smsFallback: true },
  resources: { driversReady: false, vehiclesReady: false },
  activation_test: { testTransportCompleted: false, webhookVerified: false },
};
export default function OnboardingPage() {
  const router = useRouter();
  const [token, setToken] = useState<string | null>(null);
  const [organizationId, setOrganizationId] = useState<string | null>(null);
  const [steps, setSteps] = useState<Step[]>([]);
  const [legalName, setLegalName] = useState("");
  const [tradingName, setTradingName] = useState("");
  const [registrationNumber, setRegistrationNumber] = useState("");
  const [payload, setPayload] = useState("{}");
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  async function api(
    path: string,
    init: RequestInit = {},
    org = organizationId,
  ) {
    if (!token) throw new Error("authentication_required");
    const headers = new Headers(init.headers);
    headers.set("authorization", `Bearer ${token}`);
    headers.set("content-type", "application/json");
    if (org) headers.set("x-organization-id", org);
    const response = await fetch(path, { ...init, headers });
    const body = await response.json().catch(() => null);
    if (!response.ok) throw new Error(body?.error?.code ?? "request_failed");
    return body;
  }
  async function loadSteps(org: string) {
    const result = await api("/api/v1/onboarding/steps", {}, org);
    setSteps(result.steps ?? []);
  }
  useEffect(() => {
    void (async () => {
      const supabase = createBrowserSupabase();
      const {
        data: { session },
      } = await supabase.auth.getSession();
      if (!session) {
        router.replace("/login");
        return;
      }
      setToken(session.access_token);
      const response = await fetch("/api/v1/me/workspaces", {
        headers: { authorization: `Bearer ${session.access_token}` },
      });
      const result = await response.json().catch(() => null);
      const org = result?.data?.[0]?.id as string | undefined;
      if (org) {
        setOrganizationId(org);
        const stepsResponse = await fetch("/api/v1/onboarding/steps", {
          headers: {
            authorization: `Bearer ${session.access_token}`,
            "x-organization-id": org,
          },
        });
        const stepData = await stepsResponse.json().catch(() => null);
        setSteps(stepData?.steps ?? []);
      }
      setLoading(false);
    })();
  }, [router]);
  const current = useMemo(
    () => steps.find((s) => s.status !== "complete") ?? null,
    [steps],
  );
  useEffect(() => {
    if (current)
      setPayload(
        JSON.stringify(
          { ...defaults[current.step_key], ...current.payload },
          null,
          2,
        ),
      );
  }, [current?.step_key]);
  async function createCompany(event: FormEvent) {
    event.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const result = await api(
        "/api/v1/onboarding",
        {
          method: "POST",
          body: JSON.stringify({
            legalName,
            tradingName,
            registrationNumber,
            countryCode: "SE",
            locale: "sv-SE",
            timezone: "Europe/Stockholm",
            currencyCode: "SEK",
          }),
        },
        null,
      );
      const org = result.organization_id;
      setOrganizationId(org);
      await api(
        "/api/v1/onboarding/steps",
        {
          method: "POST",
          body: JSON.stringify({
            stepKey: "company",
            payload: { legalName, tradingName, registrationNumber },
            complete: true,
          }),
        },
        org,
      );
      await loadSteps(org);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "onboarding_failed");
    } finally {
      setLoading(false);
    }
  }
  async function saveStep() {
    if (!current) return;
    setError(null);
    setLoading(true);
    try {
      const parsed = JSON.parse(payload) as Record<string, unknown>;
      await api("/api/v1/onboarding/steps", {
        method: "POST",
        body: JSON.stringify({
          stepKey: current.step_key,
          payload: parsed,
          complete: true,
        }),
      });
      await loadSteps(organizationId!);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "step_failed");
    } finally {
      setLoading(false);
    }
  }
  async function activate() {
    setLoading(true);
    setError(null);
    try {
      await api("/api/v1/onboarding/activate", { method: "POST", body: "{}" });
      router.replace("/control-center");
      router.refresh();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : "activation_failed");
      setLoading(false);
    }
  }
  if (loading && !token)
    return (
      <main className="auth-shell">
        <section className="auth-card">Laddar säker onboarding…</section>
      </main>
    );
  if (!organizationId)
    return (
      <main className="auth-shell">
        <section className="auth-copy">
          <div className="brand">
            <span className="brand-mark">T</span>Trafexa
          </div>
          <div className="eyebrow">Steg 1 av 9</div>
          <h1>Skapa företagets transportarbetsyta.</h1>
          <p className="subtitle">
            Ägarrollen sätts transaktionellt och kan inte eskaleras till en
            plattformsroll.
          </p>
        </section>
        <section className="auth-card">
          <h2>Företag</h2>
          <form onSubmit={createCompany} className="form-stack">
            <label>
              Juridiskt namn
              <input
                value={legalName}
                onChange={(e) => setLegalName(e.target.value)}
                required
              />
            </label>
            <label>
              Handelsnamn
              <input
                value={tradingName}
                onChange={(e) => setTradingName(e.target.value)}
              />
            </label>
            <label>
              Organisationsnummer
              <input
                value={registrationNumber}
                onChange={(e) => setRegistrationNumber(e.target.value)}
              />
            </label>
            {error ? (
              <div className="form-error" role="alert">
                {error}
              </div>
            ) : null}
            <button className="btn primary" disabled={loading}>
              Skapa arbetsyta
            </button>
          </form>
        </section>
      </main>
    );
  const complete =
    steps.length === 9 && steps.every((s) => s.status === "complete");
  return (
    <main className="auth-shell">
      <section className="auth-copy">
        <div className="brand">
          <span className="brand-mark">T</span>Trafexa
        </div>
        <div className="eyebrow">Produktionsreadiness</div>
        <h1>Nio steg innan aktivering.</h1>
        <div className="form-stack">
          {steps.map((s) => (
            <div key={s.step_key} className="summary-row">
              <span>{labels[s.step_key]}</span>
              <strong>{s.status === "complete" ? "Klar" : "Återstår"}</strong>
            </div>
          ))}
        </div>
      </section>
      <section className="auth-card">
        {current ? (
          <>
            <div>
              <div className="eyebrow">{labels[current.step_key]}</div>
              <h2>Konfiguration</h2>
              <p className="meta">
                Data valideras och sparas i tenantens versionsstyrda
                onboardingstate.
              </p>
            </div>
            <label>
              Stegdata (JSON)
              <textarea
                rows={14}
                value={payload}
                onChange={(e) => setPayload(e.target.value)}
              />
            </label>
            <button
              className="btn primary"
              onClick={saveStep}
              disabled={loading}
            >
              Verifiera och markera klart
            </button>
          </>
        ) : (
          <>
            <h2>Alla steg är klara</h2>
            <p className="meta">
              Aktivering blockeras i databasen om något obligatoriskt steg
              saknas.
            </p>
            <button
              className="btn primary"
              onClick={activate}
              disabled={loading || !complete}
            >
              Aktivera produktion
            </button>
          </>
        )}
        {error ? (
          <div className="form-error" role="alert">
            {error}
          </div>
        ) : null}
      </section>
    </main>
  );
}
