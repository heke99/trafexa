import type { PropsWithChildren } from "react";
import { SafeAreaView, ScrollView, StyleSheet, Text, View } from "react-native";

export function Screen({
  title,
  subtitle,
  children,
}: PropsWithChildren<{ title: string; subtitle?: string }>) {
  return (
    <SafeAreaView style={styles.safe}>
      <ScrollView contentContainerStyle={styles.container}>
        <View style={styles.brandRow}>
          <View style={styles.mark}>
            <Text style={styles.markText}>T</Text>
          </View>
          <Text style={styles.brand}>Trafexa</Text>
        </View>
        <Text style={styles.title}>{title}</Text>
        {subtitle ? <Text style={styles.subtitle}>{subtitle}</Text> : null}
        <View style={styles.content}>{children}</View>
      </ScrollView>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  safe: { flex: 1, backgroundColor: "#080b10" },
  container: { padding: 20, paddingBottom: 44 },
  brandRow: {
    flexDirection: "row",
    alignItems: "center",
    marginBottom: 28,
    gap: 10,
  },
  mark: {
    width: 34,
    height: 34,
    borderRadius: 11,
    backgroundColor: "#34d399",
    alignItems: "center",
    justifyContent: "center",
  },
  markText: { color: "#062018", fontWeight: "900", fontSize: 18 },
  brand: { color: "#f5f7fa", fontSize: 20, fontWeight: "800" },
  title: {
    color: "#f5f7fa",
    fontSize: 34,
    fontWeight: "800",
    letterSpacing: -1,
  },
  subtitle: { color: "#95a1b2", fontSize: 15, lineHeight: 22, marginTop: 8 },
  content: { marginTop: 24, gap: 14 },
});
