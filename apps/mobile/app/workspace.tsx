import { router } from "expo-router";
import * as LocalAuthentication from "expo-local-authentication";
import { useEffect, useState } from "react";
import {
  ActivityIndicator,
  Platform,
  Pressable,
  StyleSheet,
  Text,
} from "react-native";
import { Screen } from "../src/components/screen";
import { apiRequest } from "../src/lib/api";
import { getDeviceId, setSelectedOrganizationId } from "../src/lib/session";
import { getPushToken } from "../src/lib/push";

type Workspace = { id: string; display_name: string; legal_name: string };
export default function WorkspaceScreen() {
  const [items, setItems] = useState<Workspace[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  useEffect(() => {
    apiRequest<{ data: Workspace[] }>(
      "/api/v1/me/workspaces",
      {},
      { organizationRequired: false },
    )
      .then((r) => setItems(r.data))
      .catch(() => setError("Arbetsytorna kunde inte hämtas."))
      .finally(() => setLoading(false));
  }, []);
  async function choose(item: Workspace) {
    setError(null);
    const available = await LocalAuthentication.hasHardwareAsync();
    if (available) {
      const result = await LocalAuthentication.authenticateAsync({
        promptMessage: "Lås upp Trafexa",
        fallbackLabel: "Använd enhetskod",
      });
      if (!result.success) return;
    }
    await setSelectedOrganizationId(item.id);
    try {
      await apiRequest("/api/v1/devices/register", {
        method: "POST",
        body: JSON.stringify({
          deviceId: await getDeviceId(),
          platform:
            Platform.OS === "ios"
              ? "ios"
              : Platform.OS === "android"
                ? "android"
                : "web",
          appVersion: "0.2.0",
          pushToken: await getPushToken(),
          locale: "sv-SE",
          timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
        }),
      });
    } catch {
      setError(
        "Enheten registrerades inte. Försök igen innan du kör ett uppdrag.",
      );
      return;
    }
    router.replace("/");
  }
  return (
    <Screen
      title="Välj arbetsyta"
      subtitle="Dina behörigheter läses alltid från aktuell databas."
    >
      {loading ? (
        <ActivityIndicator />
      ) : (
        items.map((item) => (
          <Pressable
            key={item.id}
            style={styles.card}
            onPress={() => choose(item)}
          >
            <Text style={styles.title}>{item.display_name}</Text>
            <Text style={styles.meta}>{item.legal_name}</Text>
          </Pressable>
        ))
      )}
      {!loading && items.length === 0 ? (
        <Text style={styles.meta}>Du saknar en aktiv arbetsyta.</Text>
      ) : null}
      {error ? <Text style={styles.error}>{error}</Text> : null}
    </Screen>
  );
}
const styles = StyleSheet.create({
  card: {
    padding: 18,
    borderRadius: 14,
    backgroundColor: "#10151d",
    borderWidth: 1,
    borderColor: "#263241",
  },
  title: { color: "#f8fafc", fontWeight: "800", fontSize: 18 },
  meta: { color: "#94a3b8", marginTop: 5 },
  error: { color: "#fca5a5" },
});
