import { router } from "expo-router";
import * as Crypto from "expo-crypto";
import { Pressable, StyleSheet, Text, View } from "react-native";
import { Screen } from "../src/components/screen";
import { supabase } from "../src/lib/supabase";

async function acceptOffer() {
  const { data, error } = await supabase.schema("dispatch").rpc("accept_offer", {
    p_offer_id: "00000000-0000-0000-0000-000000000001",
    p_expected_version: 0,
    p_device_request_id: Crypto.randomUUID()
  });
  if (!error && data?.accepted) router.replace("/active");
}

export default function OffersScreen() {
  return (
    <Screen title="Uppdragserbjudanden" subtitle="Servern avgör alltid vinnaren. Appen uppdaterar aldrig transporten direkt.">
      <View style={styles.card}><View style={styles.row}><Text style={styles.id}>TRX-10431</Text><Text style={styles.timer}>00:42</Text></View><Text style={styles.route}>Solna → Arlanda</Text><Text style={styles.meta}>Express · 18 km · 1 pall · 320 kg</Text><View style={styles.actions}><Pressable style={styles.reject}><Text style={styles.rejectText}>Avvisa</Text></Pressable><Pressable style={styles.accept} onPress={acceptOffer}><Text style={styles.acceptText}>Acceptera</Text></Pressable></View></View>
      <View style={styles.card}><View style={styles.row}><Text style={styles.id}>TRX-10432</Text><Text style={styles.timer}>01:18</Text></View><Text style={styles.route}>Bromma → Södertälje</Text><Text style={styles.meta}>Standard · 34 km · 4 kolli</Text><View style={styles.actions}><Pressable style={styles.reject}><Text style={styles.rejectText}>Avvisa</Text></Pressable><Pressable style={styles.accept}><Text style={styles.acceptText}>Acceptera</Text></Pressable></View></View>
    </Screen>
  );
}

const styles = StyleSheet.create({
  card: { padding: 20, backgroundColor: "#10151d", borderRadius: 16, borderColor: "#252f3d", borderWidth: 1 }, row: { flexDirection: "row", justifyContent: "space-between" }, id: { color: "#34d399", fontWeight: "800", fontSize: 13 }, timer: { color: "#fbbf24", fontWeight: "800" }, route: { color: "#f5f7fa", fontSize: 23, fontWeight: "800", marginTop: 14 }, meta: { color: "#95a1b2", marginTop: 7 }, actions: { flexDirection: "row", gap: 10, marginTop: 20 }, reject: { flex: 1, padding: 14, borderRadius: 12, borderColor: "#334155", borderWidth: 1, alignItems: "center" }, rejectText: { color: "#f5f7fa", fontWeight: "700" }, accept: { flex: 1, padding: 14, borderRadius: 12, backgroundColor: "#34d399", alignItems: "center" }, acceptText: { color: "#062018", fontWeight: "800" }
});
