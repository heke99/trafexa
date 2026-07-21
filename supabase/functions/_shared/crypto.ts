const decoder = new TextDecoder();

function fromBase64(value: string): Uint8Array {
  return Uint8Array.from(atob(value), (character) => character.charCodeAt(0));
}

export async function decryptSecret(
  ciphertext: string,
  rawKey: string,
): Promise<string> {
  const [ivPart, dataPart] = ciphertext.split(".");
  if (!ivPart || !dataPart) throw new Error("invalid_secret_ciphertext");
  const keyBytes = fromBase64(rawKey);
  if (keyBytes.byteLength !== 32)
    throw new Error("webhook_encryption_key_must_be_32_bytes");
  const key = await crypto.subtle.importKey("raw", keyBytes, "AES-GCM", false, [
    "decrypt",
  ]);
  const plaintext = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: fromBase64(ivPart) },
    key,
    fromBase64(dataPart),
  );
  return decoder.decode(plaintext);
}
