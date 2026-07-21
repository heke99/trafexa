import { router } from "expo-router";
import { useState } from "react";
import {
  ActivityIndicator,
  Pressable,
  StyleSheet,
  Text,
  TextInput,
  View,
} from "react-native";
import { Screen } from "../src/components/screen";
import { supabase } from "../src/lib/supabase";

export default function LoginScreen() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  async function login() {
    setLoading(true);
    setError(null);
    const { error: authError } = await supabase.auth.signInWithPassword({
      email: email.trim(),
      password,
    });
    setLoading(false);
    if (authError) {
      setError("Inloggningen misslyckades.");
      return;
    }
    router.replace("/workspace");
  }
  return (
    <Screen title="Logga in" subtitle="Använd ditt Trafexa-konto.">
      <View style={styles.card}>
        <TextInput
          accessibilityLabel="E-post"
          autoCapitalize="none"
          keyboardType="email-address"
          value={email}
          onChangeText={setEmail}
          placeholder="E-post"
          placeholderTextColor="#64748b"
          style={styles.input}
        />
        <TextInput
          accessibilityLabel="Lösenord"
          secureTextEntry
          value={password}
          onChangeText={setPassword}
          placeholder="Lösenord"
          placeholderTextColor="#64748b"
          style={styles.input}
        />
        {error ? <Text style={styles.error}>{error}</Text> : null}
        <Pressable
          disabled={loading || !email || !password}
          style={styles.primary}
          onPress={login}
        >
          {loading ? (
            <ActivityIndicator />
          ) : (
            <Text style={styles.primaryText}>Logga in</Text>
          )}
        </Pressable>
      </View>
    </Screen>
  );
}
const styles = StyleSheet.create({
  card: { padding: 20, borderRadius: 16, backgroundColor: "#10151d", gap: 14 },
  input: {
    padding: 15,
    borderRadius: 12,
    borderWidth: 1,
    borderColor: "#334155",
    color: "#f8fafc",
    fontSize: 16,
  },
  primary: {
    padding: 16,
    borderRadius: 12,
    backgroundColor: "#34d399",
    alignItems: "center",
  },
  primaryText: { fontWeight: "800", color: "#062018" },
  error: { color: "#fca5a5" },
});
