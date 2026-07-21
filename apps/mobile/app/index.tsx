import { Link, router, useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import {
  ActivityIndicator,
  Pressable,
  StyleSheet,
  Text,
  View,
} from "react-native";
import { Screen } from "../src/components/screen";
import { apiRequest } from "../src/lib/api";
import { pendingEventCount } from "../src/lib/offline-queue";
import { getSelectedOrganizationId } from "../src/lib/session";
import { supabase } from "../src/lib/supabase";
import { syncOfflineEvents } from "../src/lib/sync";

type Home = {
  driver: { display_name: string };
  availability: { status: string } | null;
  active_assignment: {
    id: string;
    transport: {
      order_number: string;
      transport_type: string;
      status_version: number;
    };
    stops: unknown[];
  } | null;
  pending_offer_count: number;
};
export default function DriverHome() {
  const [data, setData] = useState<Home | null>(null);
  const [pending, setPending] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    const {
      data: { session },
    } = await supabase.auth.getSession();
    if (!session) {
      router.replace("/login");
      return;
    }
    if (!(await getSelectedOrganizationId())) {
      router.replace("/workspace");
      return;
    }
    try {
      await syncOfflineEvents();
      const response = await apiRequest<{ data: Home }>("/api/v1/driver/home");
      setData(response.data);
      setPending(await pendingEventCount());
    } catch {
      setError("Förardata kunde inte hämtas.");
    } finally {
      setLoading(false);
    }
  }, []);
  useFocusEffect(
    useCallback(() => {
      void load();
    }, [load]),
  );
  if (loading && !data)
    return (
      <Screen title="Trafexa">
        <ActivityIndicator />
      </Screen>
    );
  return (
    <Screen
      title={data ? `Hej, ${data.driver.display_name}` : "Trafexa"}
      subtitle="Aktuellt serverläge visas nedan."
    >
      <View style={styles.availability}>
        <View>
          <Text style={styles.label}>Tillgänglighet</Text>
          <Text style={styles.value}>
            {data?.availability?.status ?? "offline"}
          </Text>
        </View>
        <View
          style={[
            styles.dot,
            { opacity: data?.availability?.status === "available" ? 1 : 0.3 },
          ]}
        />
      </View>
      <View style={styles.actions}>
        <Pressable
          style={styles.secondary}
          onPress={() =>
            apiRequest("/api/v1/driver/shifts/start", { method: "POST" }).then(
              load,
            )
          }
        >
          <Text style={styles.secondaryText}>Starta pass</Text>
        </Pressable>
        <Pressable
          style={styles.secondary}
          onPress={() =>
            apiRequest("/api/v1/driver/shifts/end", { method: "POST" }).then(
              load,
            )
          }
        >
          <Text style={styles.secondaryText}>Avsluta pass</Text>
        </Pressable>
      </View>
      <Link href="/offers" asChild>
        <Pressable style={styles.primary}>
          <Text style={styles.primaryText}>
            Visa {data?.pending_offer_count ?? 0} erbjudanden
          </Text>
        </Pressable>
      </Link>
      {data?.active_assignment ? (
        <Link href="/active" asChild>
          <Pressable style={styles.card}>
            <Text style={styles.cardEyebrow}>AKTIV TRANSPORT</Text>
            <Text style={styles.cardTitle}>
              {data.active_assignment.transport.order_number}
            </Text>
            <Text style={styles.cardMeta}>
              {data.active_assignment.transport.transport_type}
            </Text>
          </Pressable>
        </Link>
      ) : (
        <View style={styles.card}>
          <Text style={styles.cardMeta}>Inget aktivt uppdrag.</Text>
        </View>
      )}
      <View style={styles.stats}>
        <View>
          <Text style={styles.statValue}>{pending}</Text>
          <Text style={styles.label}>Osynkade</Text>
        </View>
        <Pressable onPress={load}>
          <Text style={styles.statValue}>↻</Text>
          <Text style={styles.label}>Synka</Text>
        </Pressable>
      </View>
      {error ? <Text style={styles.error}>{error}</Text> : null}
    </Screen>
  );
}
const styles = StyleSheet.create({
  availability: {
    padding: 18,
    backgroundColor: "#151c26",
    borderColor: "#252f3d",
    borderWidth: 1,
    borderRadius: 16,
    flexDirection: "row",
    justifyContent: "space-between",
    alignItems: "center",
  },
  label: { color: "#95a1b2", fontSize: 12 },
  value: {
    color: "#f5f7fa",
    fontSize: 20,
    fontWeight: "700",
    marginTop: 4,
    textTransform: "capitalize",
  },
  dot: { width: 13, height: 13, borderRadius: 9, backgroundColor: "#34d399" },
  primary: {
    padding: 17,
    borderRadius: 14,
    backgroundColor: "#34d399",
    alignItems: "center",
  },
  primaryText: { color: "#062018", fontWeight: "800", fontSize: 16 },
  card: {
    padding: 20,
    borderRadius: 16,
    backgroundColor: "#10151d",
    borderColor: "#252f3d",
    borderWidth: 1,
  },
  cardEyebrow: { color: "#34d399", fontSize: 11, fontWeight: "800" },
  cardTitle: {
    color: "#f5f7fa",
    fontWeight: "800",
    fontSize: 24,
    marginTop: 9,
  },
  cardMeta: { color: "#95a1b2", marginTop: 5 },
  stats: {
    flexDirection: "row",
    justifyContent: "space-around",
    padding: 18,
    borderRadius: 16,
    backgroundColor: "#10151d",
  },
  statValue: {
    color: "#f5f7fa",
    fontSize: 22,
    fontWeight: "800",
    textAlign: "center",
  },
  actions: { flexDirection: "row", gap: 10 },
  secondary: {
    flex: 1,
    padding: 13,
    borderRadius: 12,
    borderColor: "#334155",
    borderWidth: 1,
    alignItems: "center",
  },
  secondaryText: { color: "#f8fafc", fontWeight: "700" },
  error: { color: "#fca5a5" },
});
