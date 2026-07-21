import * as Crypto from "expo-crypto";
import * as SecureStore from "expo-secure-store";

const ORGANIZATION_KEY = "trafexa.organization-id";
const DEVICE_KEY = "trafexa.device-id";

export async function getSelectedOrganizationId(): Promise<string | null> {
  return SecureStore.getItemAsync(ORGANIZATION_KEY);
}
export async function setSelectedOrganizationId(value: string): Promise<void> {
  await SecureStore.setItemAsync(ORGANIZATION_KEY, value);
}
export async function clearSelectedOrganizationId(): Promise<void> {
  await SecureStore.deleteItemAsync(ORGANIZATION_KEY);
}
export async function getDeviceId(): Promise<string> {
  const existing = await SecureStore.getItemAsync(DEVICE_KEY);
  if (existing) return existing;
  const value = Crypto.randomUUID();
  await SecureStore.setItemAsync(DEVICE_KEY, value);
  return value;
}
