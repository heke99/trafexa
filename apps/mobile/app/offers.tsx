import { router, useFocusEffect } from "expo-router";
import * as Crypto from "expo-crypto";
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

type Offer = {
  id: string;
  order_number: string;
  transport_type: string;
  service_level: string;
  version: number;
  expires_at: string;
  pickup: { name?: string; city?: string } | null;
  delivery: { name?: string; city?: string } | null;
};
export default function OffersScreen() {
  const [offers, setOffers] = useState<Offer[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const result = await apiRequest<{ data: Offer[] }>("/api/v1/offers");
      setOffers(result.data);
    } catch {
      setError("Erbjudandena kunde inte hämtas.");
    } finally {
      setLoading(false);
    }
  }, []);
  useFocusEffect(
    useCallback(() => {
      void load();
    }, [load]),
  );
  async function accept(offer: Offer) {
    setError(null);
    try {
      const result = await apiRequest<{ accepted: boolean; reason?: string }>(
        `/api/v1/offers/${offer.id}/accept`,
        {
          method: "POST",
          body: JSON.stringify({
            expectedVersion: offer.version,
            deviceRequestId: Crypto.randomUUID(),
          }),
        },
      );
      if (result.accepted) router.replace("/active");
      else setError(result.reason ?? "Erbjudandet kunde inte accepteras.");
    } catch {
      setError("Erbjudandet kunde inte accepteras.");
      await load();
    }
  }
  async function reject(offer: Offer) {
    try {
      await apiRequest(`/api/v1/offers/${offer.id}/reject`, {
        method: "POST",
        body: JSON.stringify({
          reasonCode: "driver_unavailable",
          deviceRequestId: Crypto.randomUUID(),
        }),
      });
      await load();
    } catch {
      setError("Erbjudandet kunde inte avvisas.");
    }
  }
  return (
    <Screen
      title="Uppdragserbjudanden"
      subtitle="Servern återkvalificerar alltid resursen innan acceptans."
    >
      {loading ? (
        <ActivityIndicator />
      ) : (
        offers.map((offer) => (
          <View key={offer.id} style={styles.card}>
            <View style={styles.row}>
              <Text style={styles.id}>{offer.order_number}</Text>
              <Text style={styles.timer}>
                {Math.max(
                  0,
                  Math.ceil((Date.parse(offer.expires_at) - Date.now()) / 1000),
                )}{" "}
                s
              </Text>
            </View>
            <Text style={styles.route}>
              {offer.pickup?.city ?? offer.pickup?.name ?? "Hämtning"} →{" "}
              {offer.delivery?.city ?? offer.delivery?.name ?? "Leverans"}
            </Text>
            <Text style={styles.meta}>
              {offer.service_level} · {offer.transport_type}
            </Text>
            <View style={styles.actions}>
              <Pressable style={styles.reject} onPress={() => reject(offer)}>
                <Text style={styles.rejectText}>Avvisa</Text>
              </Pressable>
              <Pressable style={styles.accept} onPress={() => accept(offer)}>
                <Text style={styles.acceptText}>Acceptera</Text>
              </Pressable>
            </View>
          </View>
        ))
      )}
      {!loading && offers.length === 0 ? (
        <Text style={styles.meta}>Inga aktiva erbjudanden.</Text>
      ) : null}
      {error ? <Text style={styles.error}>{error}</Text> : null}
    </Screen>
  );
}
const styles = StyleSheet.create({
  card: {
    padding: 20,
    backgroundColor: "#10151d",
    borderRadius: 16,
    borderColor: "#252f3d",
    borderWidth: 1,
  },
  row: { flexDirection: "row", justifyContent: "space-between" },
  id: { color: "#34d399", fontWeight: "800", fontSize: 13 },
  timer: { color: "#fbbf24", fontWeight: "800" },
  route: { color: "#f5f7fa", fontSize: 23, fontWeight: "800", marginTop: 14 },
  meta: { color: "#95a1b2", marginTop: 7 },
  actions: { flexDirection: "row", gap: 10, marginTop: 20 },
  reject: {
    flex: 1,
    padding: 14,
    borderRadius: 12,
    borderColor: "#334155",
    borderWidth: 1,
    alignItems: "center",
  },
  rejectText: { color: "#f5f7fa", fontWeight: "700" },
  accept: {
    flex: 1,
    padding: 14,
    borderRadius: 12,
    backgroundColor: "#34d399",
    alignItems: "center",
  },
  acceptText: { color: "#062018", fontWeight: "800" },
  error: { color: "#fca5a5" },
});
