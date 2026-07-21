import { CameraView, useCameraPermissions } from "expo-camera";
import * as Crypto from "expo-crypto";
import { router, useLocalSearchParams } from "expo-router";
import { useRef, useState } from "react";
import {
  ActivityIndicator,
  Pressable,
  StyleSheet,
  Text,
  TextInput,
  View,
} from "react-native";
import { Screen } from "../src/components/screen";
import { apiRequest } from "../src/lib/api";

type Prepared = {
  document_id: string;
  document_version_id: string;
  signed_upload: { signed_url: string };
};
function hex(buffer: ArrayBuffer) {
  return Array.from(new Uint8Array(buffer))
    .map((x) => x.toString(16).padStart(2, "0"))
    .join("");
}
export default function PodScreen() {
  const { assignmentId } = useLocalSearchParams<{ assignmentId: string }>();
  const [permission, requestPermission] = useCameraPermissions();
  const camera = useRef<CameraView>(null);
  const [recipient, setRecipient] = useState("");
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  async function submit() {
    if (!assignmentId || !camera.current || recipient.trim().length < 2) return;
    setBusy(true);
    setMessage(null);
    try {
      const photo = await camera.current.takePictureAsync({ quality: 0.7 });
      if (!photo) throw new Error("photo_failed");
      const bytes = await (await fetch(photo.uri)).arrayBuffer();
      const digest = await Crypto.digest(
        Crypto.CryptoDigestAlgorithm.SHA256,
        bytes,
      );
      const checksum = hex(digest);
      const prepared = await apiRequest<Prepared>(
        `/api/v1/assignments/${assignmentId}/documents`,
        {
          method: "POST",
          body: JSON.stringify({
            documentType: "proof_of_delivery",
            filename: `pod-${Date.now()}.jpg`,
            mimeType: "image/jpeg",
            sizeBytes: bytes.byteLength,
            checksumSha256: checksum,
          }),
        },
        { idempotencyKey: Crypto.randomUUID() },
      );
      const upload = await fetch(prepared.signed_upload.signed_url, {
        method: "PUT",
        headers: { "content-type": "image/jpeg" },
        body: bytes,
      });
      if (!upload.ok) throw new Error("upload_failed");
      await apiRequest("/api/v1/documents/finalize", {
        method: "POST",
        body: JSON.stringify({
          documentVersionId: prepared.document_version_id,
        }),
      });
      await apiRequest(
        `/api/v1/assignments/${assignmentId}/proof-of-delivery`,
        {
          method: "POST",
          body: JSON.stringify({
            recipientName: recipient.trim(),
            documentIds: [prepared.document_id],
            deliveredAt: new Date().toISOString(),
          }),
        },
        { idempotencyKey: Crypto.randomUUID() },
      );
      setMessage("Leveransbeviset har skickats för skanning och verifiering.");
      setTimeout(() => router.replace("/active"), 800);
    } catch {
      setMessage(
        "Leveransbeviset kunde inte skickas. Det går att försöka igen.",
      );
    } finally {
      setBusy(false);
    }
  }
  if (!permission)
    return (
      <Screen title="Leveransbevis">
        <ActivityIndicator />
      </Screen>
    );
  if (!permission.granted)
    return (
      <Screen title="Leveransbevis" subtitle="Kamerabehörighet krävs.">
        <Pressable style={styles.button} onPress={requestPermission}>
          <Text style={styles.buttonText}>Tillåt kamera</Text>
        </Pressable>
      </Screen>
    );
  return (
    <Screen
      title="Leveransbevis"
      subtitle="Foto, mottagare och tid binds till uppdraget."
    >
      <View style={styles.camera}>
        <CameraView ref={camera} style={StyleSheet.absoluteFill} />
      </View>
      <TextInput
        style={styles.input}
        value={recipient}
        onChangeText={setRecipient}
        placeholder="Mottagarens namn"
        placeholderTextColor="#64748b"
      />
      <Pressable disabled={busy} style={styles.button} onPress={submit}>
        <Text style={styles.buttonText}>
          {busy ? "Skickar…" : "Fotografera och skicka POD"}
        </Text>
      </Pressable>
      {message ? <Text style={styles.message}>{message}</Text> : null}
    </Screen>
  );
}
const styles = StyleSheet.create({
  camera: { height: 320, borderRadius: 16, overflow: "hidden" },
  input: {
    backgroundColor: "#10151d",
    borderColor: "#334155",
    borderWidth: 1,
    borderRadius: 12,
    padding: 15,
    color: "#fff",
  },
  button: {
    padding: 16,
    borderRadius: 12,
    backgroundColor: "#34d399",
    alignItems: "center",
  },
  buttonText: { fontWeight: "800", color: "#062018" },
  message: { color: "#cbd5e1" },
});
