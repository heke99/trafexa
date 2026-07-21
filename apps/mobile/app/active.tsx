import { router, useFocusEffect } from "expo-router";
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
import {
  enqueueOfflineEvent,
  nextSequenceNumber,
} from "../src/lib/offline-queue";
import { getDeviceId } from "../src/lib/session";
import { syncOfflineEvents } from "../src/lib/sync";
import { startAssignmentTracking } from "../src/lib/tracking";

type Stop = {
  id: string;
  sequence: number;
  type: string;
  status: string;
  instructions?: string;
  location: {
    name: string;
    address_line_1: string;
    postal_code: string;
    city: string;
  };
};
type Assignment = {
  id: string;
  transport: {
    id: string;
    order_number: string;
    status: string;
    status_version: number;
  };
  stops: Stop[];
};
type Home = { active_assignment: Assignment | null };
const transitionFor = (assignment: Assignment) => {
  const next = assignment.stops.find((stop) => stop.status !== "completed");
  if (!next)
    return {
      eventType: "proof_of_delivery_submitted",
      toStatus: "proof_of_delivery_submitted",
      label: "Skicka leveransbevis",
      stop: null,
    };
  if (next.type === "pickup")
    return {
      eventType: "arrived_at_pickup",
      toStatus: "arrived_at_pickup",
      label: "Jag är framme vid hämtning",
      stop: next,
    };
  return {
    eventType: "arrived_at_delivery",
    toStatus: "arrived_at_delivery",
    label: "Jag är framme vid leverans",
    stop: next,
  };
};
export default function ActiveAssignment() {
  const [data, setData] = useState<Assignment | null>(null);
  const [loading, setLoading] = useState(true);
  const [message, setMessage] = useState<string | null>(null);
  const load = useCallback(async () => {
    setLoading(true);
    try {
      const result = await apiRequest<{ data: Home }>("/api/v1/driver/home");
      setData(result.data.active_assignment);
    } finally {
      setLoading(false);
    }
  }, []);
  useFocusEffect(
    useCallback(() => {
      void load();
    }, [load]),
  );
  useFocusEffect(
    useCallback(() => {
      if (data?.id) void startAssignmentTracking(data.id);
    }, [data?.id]),
  );
  async function save() {
    if (!data) return;
    const transition = transitionFor(data);
    await enqueueOfflineEvent({
      deviceId: await getDeviceId(),
      transportOrderId: data.transport.id,
      assignmentId: data.id,
      sequenceNumber: await nextSequenceNumber(data.id),
      occurredAtDevice: new Date().toISOString(),
      expectedTransportVersion: data.transport.status_version,
      toStatus: transition.toStatus,
      eventType: transition.eventType,
      payload: {},
    });
    const result = await syncOfflineEvents();
    setMessage(
      result.accepted
        ? "Statusen synkroniserades."
        : result.retrying
          ? "Statusen sparades offline och synkas automatiskt."
          : "Statusen avvisades av servern.",
    );
    await load();
  }
  if (loading)
    return (
      <Screen title="Aktivt uppdrag">
        <ActivityIndicator />
      </Screen>
    );
  if (!data)
    return (
      <Screen title="Aktivt uppdrag" subtitle="Du har inget aktivt uppdrag.">
        <Pressable style={styles.secondary} onPress={() => router.replace("/")}>
          <Text style={styles.secondaryText}>Till startsidan</Text>
        </Pressable>
      </Screen>
    );
  const transition = transitionFor(data);
  const stop = transition.stop;
  return (
    <Screen
      title={data.transport.order_number}
      subtitle={`Aktuell status: ${data.transport.status}`}
    >
      <View style={styles.map}>
        <Text style={styles.mapText}>Rutt och GPS</Text>
        <Text style={styles.mapMeta}>Kartadapter väljs per tenant</Text>
      </View>
      {stop ? (
        <View style={styles.card}>
          <Text style={styles.eyebrow}>
            {stop.type.toUpperCase()} {stop.sequence}
          </Text>
          <Text style={styles.title}>{stop.location.name}</Text>
          <Text style={styles.meta}>
            {stop.location.address_line_1}, {stop.location.postal_code}{" "}
            {stop.location.city}
          </Text>
          {stop.instructions ? (
            <Text style={styles.instructions}>{stop.instructions}</Text>
          ) : null}
        </View>
      ) : null}
      <Pressable style={styles.primary} onPress={save}>
        <Text style={styles.primaryText}>{transition.label}</Text>
      </Pressable>
      {transition.eventType === "proof_of_delivery_submitted" ? (
        <Pressable
          style={styles.secondary}
          onPress={() =>
            router.push({ pathname: "/pod", params: { assignmentId: data.id } })
          }
        >
          <Text style={styles.secondaryText}>Öppna leveransbevis</Text>
        </Pressable>
      ) : null}
      {message ? <Text style={styles.message}>{message}</Text> : null}
    </Screen>
  );
}
const styles = StyleSheet.create({
  map: {
    minHeight: 180,
    borderRadius: 16,
    backgroundColor: "#111a22",
    borderColor: "#252f3d",
    borderWidth: 1,
    alignItems: "center",
    justifyContent: "center",
  },
  mapText: { color: "#f5f7fa", fontWeight: "800", fontSize: 20 },
  mapMeta: { color: "#34d399", marginTop: 6 },
  card: {
    padding: 20,
    borderRadius: 16,
    backgroundColor: "#10151d",
    borderColor: "#252f3d",
    borderWidth: 1,
  },
  eyebrow: { color: "#34d399", fontWeight: "800", fontSize: 11 },
  title: { color: "#f5f7fa", fontSize: 23, fontWeight: "800", marginTop: 9 },
  meta: { color: "#95a1b2", marginTop: 5 },
  instructions: { color: "#cbd5e1", lineHeight: 21, marginTop: 16 },
  primary: {
    padding: 17,
    borderRadius: 14,
    backgroundColor: "#34d399",
    alignItems: "center",
  },
  primaryText: { color: "#062018", fontSize: 16, fontWeight: "800" },
  secondary: {
    padding: 14,
    borderRadius: 12,
    borderColor: "#334155",
    borderWidth: 1,
    alignItems: "center",
  },
  secondaryText: { color: "#f5f7fa", fontWeight: "700" },
  message: { color: "#cbd5e1" },
});
