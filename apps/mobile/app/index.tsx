import { Link } from "expo-router";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { Screen } from "../src/components/screen";

export default function DriverHome() {
  return (
    <Screen title="God kväll, Sara" subtitle="Du är tillgänglig för nya uppdrag i Stockholm Drift.">
      <View style={styles.availability}><View><Text style={styles.label}>Arbetspass</Text><Text style={styles.value}>Tillgänglig</Text></View><View style={styles.dot} /></View>
      <Link href="/offers" asChild><Pressable style={styles.primary}><Text style={styles.primaryText}>Visa 2 erbjudanden</Text></Pressable></Link>
      <Link href="/active" asChild><Pressable style={styles.card}><Text style={styles.cardEyebrow}>AKTIV TRANSPORT</Text><Text style={styles.cardTitle}>TRX-10428</Text><Text style={styles.cardMeta}>Malmö → Helsingborg · ETA 18:42</Text></Pressable></Link>
      <View style={styles.stats}><View><Text style={styles.statValue}>6</Text><Text style={styles.label}>Idag</Text></View><View><Text style={styles.statValue}>98%</Text><Text style={styles.label}>Punktlighet</Text></View><View><Text style={styles.statValue}>0</Text><Text style={styles.label}>Osynkade</Text></View></View>
    </Screen>
  );
}

const styles = StyleSheet.create({
  availability: { padding: 18, backgroundColor: "#151c26", borderColor: "#252f3d", borderWidth: 1, borderRadius: 16, flexDirection: "row", justifyContent: "space-between", alignItems: "center" },
  label: { color: "#95a1b2", fontSize: 12 }, value: { color: "#f5f7fa", fontSize: 20, fontWeight: "700", marginTop: 4 }, dot: { width: 13, height: 13, borderRadius: 9, backgroundColor: "#34d399" },
  primary: { padding: 17, borderRadius: 14, backgroundColor: "#34d399", alignItems: "center" }, primaryText: { color: "#062018", fontWeight: "800", fontSize: 16 },
  card: { padding: 20, borderRadius: 16, backgroundColor: "#10151d", borderColor: "#252f3d", borderWidth: 1 }, cardEyebrow: { color: "#34d399", fontSize: 11, fontWeight: "800", letterSpacing: 1.3 }, cardTitle: { color: "#f5f7fa", fontWeight: "800", fontSize: 24, marginTop: 9 }, cardMeta: { color: "#95a1b2", marginTop: 5 },
  stats: { flexDirection: "row", justifyContent: "space-around", padding: 18, borderRadius: 16, backgroundColor: "#10151d", borderColor: "#252f3d", borderWidth: 1 }, statValue: { color: "#f5f7fa", fontSize: 22, fontWeight: "800", textAlign: "center", marginBottom: 4 }
});
