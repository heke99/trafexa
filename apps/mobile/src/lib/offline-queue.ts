import AsyncStorage from "@react-native-async-storage/async-storage";
import * as Crypto from "expo-crypto";

const STORAGE_KEY = "trafexa.offline-events.v4";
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
  stopId: string | null;
  sequenceNumber: number;
  occurredAtDevice: string;
  expectedAssignmentVersion: number;
  eventType: string;
  payload: Record<string, unknown>;
  payloadSchemaVersion: 1;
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

export async function nextSequenceNumber(assignmentId: string): Promise<number> {
  const key = SEQUENCE_PREFIX + assignmentId;
  const current = Number((await AsyncStorage.getItem(key)) ?? "0");
  const next = current + 1;
  await AsyncStorage.setItem(key, String(next));
  return next;
}

export async function pendingEventsForAssignment(assignmentId: string): Promise<number> {
  return (await readQueue()).filter(
    (event) =>
      event.assignmentId === assignmentId &&
      ["pending", "syncing", "retrying"].includes(event.syncStatus),
  ).length;
}

export async function enqueueOfflineEvent(
  input: Omit<
    OfflineEvent,
    | "clientEventId"
    | "payloadSchemaVersion"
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
    payloadSchemaVersion: 1,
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
      (event) =>
        ["pending", "retrying", "syncing"].includes(event.syncStatus) &&
        (!event.nextRetryAt || Date.parse(event.nextRetryAt) <= now),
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
  const queue = await readQueue();
  await writeQueue(
    queue.map((event) =>
      event.clientEventId === clientEventId
        ? { ...event, ...patch, updatedAt: new Date().toISOString() }
        : event,
    ),
  );
}

export async function rebaseFollowingEvents(
  assignmentId: string,
  acceptedSequence: number,
  nextAssignmentVersion: number,
) {
  const queue = await readQueue();
  let offset = 0;
  await writeQueue(
    queue.map((event) => {
      if (
        event.assignmentId !== assignmentId ||
        event.sequenceNumber <= acceptedSequence ||
        !["pending", "retrying"].includes(event.syncStatus)
      )
        return event;
      const rebased = {
        ...event,
        expectedAssignmentVersion: nextAssignmentVersion + offset,
        updatedAt: new Date().toISOString(),
      };
      offset += 1;
      return rebased;
    }),
  );
}

export async function pendingEventCount() {
  return (await readQueue()).filter((event) =>
    ["pending", "retrying", "syncing"].includes(event.syncStatus),
  ).length;
}

export async function pruneSyncedEvents() {
  const queue = await readQueue();
  const cutoff = Date.now() - 7 * 86400000;
  await writeQueue(
    queue.filter(
      (event) =>
        event.syncStatus !== "accepted" ||
        Date.parse(event.receivedAtServer ?? event.occurredAtDevice) > cutoff,
    ),
  );
}

export async function clearOfflineData() {
  const queue = await readQueue();
  const sequenceKeys = [...new Set(queue.map((event) => SEQUENCE_PREFIX + event.assignmentId))];
  await AsyncStorage.multiRemove([STORAGE_KEY, ...sequenceKeys]);
}
