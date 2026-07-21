import AsyncStorage from "@react-native-async-storage/async-storage";
import * as Crypto from "expo-crypto";

const STORAGE_KEY = "trafexa.offline-events.v3";
const SEQUENCE_PREFIX = "trafexa.sequence.";
export type OfflineSyncStatus =
  | "pending"
  | "syncing"
  | "retrying"
  | "accepted"
  | "business_rejected"
  | "superseded"
  | "dead_letter";
export interface OfflineEvent {
  clientEventId: string;
  deviceId: string;
  transportOrderId: string;
  assignmentId: string;
  sequenceNumber: number;
  occurredAtDevice: string;
  expectedTransportVersion: number;
  toStatus: string;
  eventType: string;
  payload: Record<string, unknown>;
  schemaVersion: 1;
  syncStatus: OfflineSyncStatus;
  retryCount: number;
  nextRetryAt: string | null;
  lastErrorCode: string | null;
  serverReason: string | null;
  receivedAtServer: string | null;
  createdAt: string;
  updatedAt: string;
}
async function readQueue(): Promise<OfflineEvent[]> {
  const value = await AsyncStorage.getItem(STORAGE_KEY);
  if (!value) return [];
  try {
    const parsed = JSON.parse(value);
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}
async function writeQueue(events: OfflineEvent[]) {
  await AsyncStorage.setItem(STORAGE_KEY, JSON.stringify(events.slice(-1000)));
}
export async function nextSequenceNumber(
  assignmentId: string,
): Promise<number> {
  const key = SEQUENCE_PREFIX + assignmentId;
  const current = Number((await AsyncStorage.getItem(key)) ?? "0");
  const next = current + 1;
  await AsyncStorage.setItem(key, String(next));
  return next;
}
export async function enqueueOfflineEvent(
  input: Omit<
    OfflineEvent,
    | "clientEventId"
    | "schemaVersion"
    | "syncStatus"
    | "retryCount"
    | "nextRetryAt"
    | "lastErrorCode"
    | "serverReason"
    | "receivedAtServer"
    | "createdAt"
    | "updatedAt"
  >,
) {
  const now = new Date().toISOString();
  const event: OfflineEvent = {
    ...input,
    clientEventId: Crypto.randomUUID(),
    schemaVersion: 1,
    syncStatus: "pending",
    retryCount: 0,
    nextRetryAt: null,
    lastErrorCode: null,
    serverReason: null,
    receivedAtServer: null,
    createdAt: now,
    updatedAt: now,
  };
  const queue = await readQueue();
  queue.push(event);
  await writeQueue(queue);
  return event;
}
export async function getSyncableEvents() {
  const now = Date.now();
  return (await readQueue())
    .filter(
      (e) =>
        ["pending", "retrying", "syncing"].includes(e.syncStatus) &&
        (!e.nextRetryAt || Date.parse(e.nextRetryAt) <= now),
    )
    .sort(
      (a, b) =>
        a.assignmentId.localeCompare(b.assignmentId) ||
        a.sequenceNumber - b.sequenceNumber,
    );
}
export async function updateEvent(
  clientEventId: string,
  patch: Partial<OfflineEvent>,
) {
  const q = await readQueue();
  await writeQueue(
    q.map((e) =>
      e.clientEventId === clientEventId
        ? { ...e, ...patch, updatedAt: new Date().toISOString() }
        : e,
    ),
  );
}
export async function pendingEventCount() {
  return (await readQueue()).filter((e) =>
    ["pending", "retrying", "syncing"].includes(e.syncStatus),
  ).length;
}
export async function pruneSyncedEvents() {
  const q = await readQueue();
  const cutoff = Date.now() - 7 * 86400000;
  await writeQueue(
    q.filter(
      (e) =>
        e.syncStatus !== "accepted" ||
        Date.parse(e.receivedAtServer ?? e.occurredAtDevice) > cutoff,
    ),
  );
}
export async function clearOfflineData() {
  await AsyncStorage.multiRemove([STORAGE_KEY]);
}
