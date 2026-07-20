import { Pressable, StyleSheet, Text, View } from "react-native";
import { Screen } from "../src/components/screen";
import { enqueueOfflineEvent } from "../src/lib/offline-queue";

async function saveArrival() {
  await enqueueOfflineEvent({
    device_id: "local-device",
    transport_order_id: "00000000-0000-0000-0000-000000000101",
    assignment_id: "00000000-0000-0000-0000-000000000201",
    sequence_number: Date.now(),
    occurred_at_device: new Date().toISOString(),
    payload_version: 1,
    event_type: "arrived_at_pickup",
    payload: { organization_id: "00000000-0000-0000-0000-000000000001" }
  });
}

export default function ActiveAssignment() {
  return (
    <Screen title="TRX-10428" subtitle="Aktivt uppdrag · nästa stopp är hämtning.">
      <View style={styles.map}><Text style={styles.mapText}>Kartadapter</Text><Text style={styles.mapMeta}>12 min · 7,4 km</Text></View>
      <View style={styles.card}><Text style={styles.eyebrow}>HÄMTNING 1 AV 2</Text><Text style={styles.title}>Industrigatan 12</Text><Text style={styles.meta}>211 20 Malmö · Port 4</Text><Text style={styles.instructions}>Ring lageransvarig vid ankomst. Fotografera obruten plombering.</Text></View>
      <Pressable style={styles.primary} onPress={saveArrival}><Text style={styles.primaryText}>Jag är framme</Text></Pressable>
      <View style={styles.actions}><Pressable style={styles.secondary}><Text style={styles.secondaryText}>Navigation</Text></Pressable><Pressable style={styles.secondary}><Text style={styles.secondaryText}>Rapportera avvikelse</Text></Pressable></View>
    </Screen>
  );
}

const styles = StyleSheet.create({
  map: { minHeight: 220, borderRadius: 16, backgroundColor: "#111a22", borderColor: "#252f3d", borderWidth: 1, alignItems: "center", justifyContent: "center" }, mapText: { color: "#f5f7fa", fontWeight: "800", fontSize: 20 }, mapMeta: { color: "#34d399", marginTop: 6 }, card: { padding: 20, borderRadius: 16, backgroundColor: "#10151d", borderColor: "#252f3d", borderWidth: 1 }, eyebrow: { color: "#34d399", fontWeight: "800", fontSize: 11, letterSpacing: 1.2 }, title: { color: "#f5f7fa", fontSize: 23, fontWeight: "800", marginTop: 9 }, meta: { color: "#95a1b2", marginTop: 5 }, instructions: { color: "#cbd5e1", lineHeight: 21, marginTop: 16 }, primary: { padding: 17, borderRadius: 14, backgroundColor: "#34d399", alignItems: "center" }, primaryText: { color: "#062018", fontSize: 16, fontWeight: "800" }, actions: { flexDirection: "row", gap: 10 }, secondary: { flex: 1, padding: 14, borderRadius: 12, borderColor: "#334155", borderWidth: 1, alignItems: "center" }, secondaryText: { color: "#f5f7fa", fontWeight: "700", textAlign: "center" }
});
