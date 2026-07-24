import { router, useFocusEffect } from "expo-router";
import { useCallback, useState } from "react";
import { ActivityIndicator, Pressable, StyleSheet, Text, View } from "react-native";
import { Screen } from "../src/components/screen";
import { apiRequest } from "../src/lib/api";
import { enqueueOfflineEvent, nextSequenceNumber, pendingEventsForAssignment } from "../src/lib/offline-queue";
import { getDeviceId } from "../src/lib/session";
import { syncOfflineEvents } from "../src/lib/sync";
import { flushTrackingPositions, startAssignmentTracking } from "../src/lib/tracking";

type Stop = {
  id: string;
  sequence: number;
  type: "pickup" | "delivery" | string;
  status: string;
  instructions?: string;
  location: { name: string; address_line_1: string; postal_code: string; city: string };
};
type Assignment = {
  id: string;
  assignment_version: number;
  transport: { id: string; order_number: string; status: string; status_version: number };
  stops: Stop[];
};
type Home = { active_assignment: Assignment | null };
type Transition = { eventType: string; label: string; stop: Stop } | { eventType: null; label: string; stop: null };

function transitionFor(assignment: Assignment): Transition {
  const next = assignment.stops.find((stop) => !["completed", "skipped"].includes(stop.status));
  if (!next) return { eventType: null, label: "Öppna leveransbevis", stop: null };
  const pickup = next.type === "pickup";
  switch (next.status) {
    case "pending":
      return { eventType: pickup ? "en_route_to_pickup" : "en_route_to_delivery", label: pickup ? "Starta körning till hämtning" : "Starta körning till leverans", stop: next };
    case "approaching":
      return { eventType: pickup ? "arrived_at_pickup" : "arrived_at_delivery", label: pickup ? "Jag är framme vid hämtning" : "Jag är framme vid leverans", stop: next };
    case "arrived":
      return { eventType: pickup ? "loading" : "unloading", label: pickup ? "Starta lastning" : "Starta lossning", stop: next };
    case "in_service":
      return { eventType: pickup ? "loaded" : "delivered", label: pickup ? "Lastning klar" : "Leverans klar", stop: next };
    default:
      return { eventType: null, label: "Åtgärd kräver transportledning", stop: next };
  }
}

export default function ActiveAssignment() {
  const [data, setData] = useState<Assignment | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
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
  useFocusEffect(useCallback(() => { void load(); void flushTrackingPositions(); }, [load]));
  useFocusEffect(useCallback(() => { if (data?.id) void startAssignmentTracking(data.id); }, [data?.id]));

  async function save() {
    if (!data || saving) return;
    const transition = transitionFor(data);
    if (!transition.eventType || !transition.stop) {
      if (!transition.stop) router.push({ pathname: "/pod", params: { assignmentId: data.id } });
      return;
    }
    setSaving(true);
    try {
      const queuedBefore = await pendingEventsForAssignment(data.id);
      await enqueueOfflineEvent({
        deviceId: await getDeviceId(),
        transportOrderId: data.transport.id,
        assignmentId: data.id,
        stopId: transition.stop.id,
        sequenceNumber: await nextSequenceNumber(data.id),
        occurredAtDevice: new Date().toISOString(),
        expectedAssignmentVersion: data.assignment_version + queuedBefore,
        eventType: transition.eventType,
        payload: {},
      });
      const result = await syncOfflineEvents();
      setMessage(
        result.accepted
          ? "Statusen synkroniserades."
          : result.retrying
            ? "Statusen sparades offline. Nästa steg låses tills den har synkroniserats."
            : "Statusen avvisades av servern. Uppdatera uppdraget innan du fortsätter.",
      );
      if (result.accepted) await load();
    } finally {
      setSaving(false);
    }
  }

  if (loading) return <Screen title="Aktivt uppdrag"><ActivityIndicator /></Screen>;
  if (!data) return (
    <Screen title="Aktivt uppdrag" subtitle="Du har inget aktivt uppdrag.">
      <Pressable style={styles.secondary} onPress={() => router.replace("/")}><Text style={styles.secondaryText}>Till startsidan</Text></Pressable>
    </Screen>
  );
  const transition = transitionFor(data);
  const stop = transition.stop;
  return (
    <Screen title={data.transport.order_number} subtitle={`Aktuell status: ${data.transport.status}`}>
      <View style={styles.map}><Text style={styles.mapText}>Rutt och GPS</Text><Text style={styles.mapMeta}>Positionsdelning är aktiv under uppdraget</Text></View>
      {stop ? (
        <View style={styles.card}>
          <Text style={styles.eyebrow}>{stop.type.toUpperCase()} {stop.sequence}</Text>
          <Text style={styles.title}>{stop.location.name}</Text>
          <Text style={styles.meta}>{stop.location.address_line_1}, {stop.location.postal_code} {stop.location.city}</Text>
          {stop.instructions ? <Text style={styles.instructions}>{stop.instructions}</Text> : null}
          <Text style={styles.status}>Stoppstatus: {stop.status}</Text>
        </View>
      ) : null}
      <Pressable style={styles.primary} onPress={save} disabled={saving || (!!stop && !transition.eventType)}>
        <Text style={styles.primaryText}>{saving ? "Sparar…" : transition.label}</Text>
      </Pressable>
      {message ? <Text style={styles.message}>{message}</Text> : null}
    </Screen>
  );
}

const styles = StyleSheet.create({
  map: { minHeight: 180, borderRadius: 16, backgroundColor: "#111a22", borderColor: "#252f3d", borderWidth: 1, alignItems: "center", justifyContent: "center" },
  mapText: { color: "#f5f7fa", fontWeight: "800", fontSize: 20 },
  mapMeta: { color: "#34d399", marginTop: 6 },
  card: { padding: 20, borderRadius: 16, backgroundColor: "#10151d", borderColor: "#252f3d", borderWidth: 1 },
  eyebrow: { color: "#34d399", fontWeight: "800", fontSize: 11 },
  title: { color: "#f5f7fa", fontSize: 23, fontWeight: "800", marginTop: 9 },
  meta: { color: "#95a1b2", marginTop: 5 },
  status: { color: "#94a3b8", marginTop: 12 },
  instructions: { color: "#cbd5e1", lineHeight: 21, marginTop: 16 },
  primary: { padding: 17, borderRadius: 14, backgroundColor: "#34d399", alignItems: "center" },
  primaryText: { color: "#062018", fontSize: 16, fontWeight: "800" },
  secondary: { padding: 14, borderRadius: 12, borderColor: "#334155", borderWidth: 1, alignItems: "center" },
  secondaryText: { color: "#f5f7fa", fontWeight: "700" },
  message: { color: "#cbd5e1" },
});
