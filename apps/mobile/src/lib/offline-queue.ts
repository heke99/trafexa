import AsyncStorage from "@react-native-async-storage/async-storage";
import * as Crypto from "expo-crypto";

const STORAGE_KEY = "trafexa.offline-events.v1";

export interface OfflineEvent {
  client_event_id: string;
  device_id: string;
  transport_order_id: string;
  assignment_id: string;
  sequence_number: number;
  occurred_at_device: string;
  received_at_server?: string;
  payload_version: number;
  sync_status: "pending" | "syncing" | "accepted" | "rejected";
  event_type: string;
  payload: Record<string, unknown>;
}

async function readQueue(): Promise<OfflineEvent[]> {
  const value = await AsyncStorage.getItem(STORAGE_KEY);
  if (!value) return [];
  try { return JSON.parse(value) as OfflineEvent[]; } catch { return []; }
}

async function writeQueue(events: OfflineEvent[]): Promise<void> {
  await AsyncStorage.setItem(STORAGE_KEY, JSON.stringify(events));
}

export async function enqueueOfflineEvent(input: Omit<OfflineEvent, "client_event_id" | "sync_status">): Promise<OfflineEvent> {
  const event: OfflineEvent = { ...input, client_event_id: Crypto.randomUUID(), sync_status: "pending" };
  const queue = await readQueue();
  queue.push(event);
  await writeQueue(queue);
  return event;
}

export async function getPendingEvents(): Promise<OfflineEvent[]> {
  return (await readQueue()).filter((event) => event.sync_status === "pending" || event.sync_status === "syncing");
}

export async function markEvent(clientEventId: string, syncStatus: OfflineEvent["sync_status"]): Promise<void> {
  const queue = await readQueue();
  await writeQueue(queue.map((event) => event.client_event_id === clientEventId ? { ...event, sync_status: syncStatus } : event));
}

export async function pruneSyncedEvents(): Promise<void> {
  const queue = await readQueue();
  await writeQueue(queue.filter((event) => event.sync_status !== "accepted"));
}
