import AsyncStorage from "@react-native-async-storage/async-storage";
import * as Location from "expo-location";
import * as TaskManager from "expo-task-manager";
import { apiRequest } from "./api";
import { getDeviceId } from "./session";

const TASK = "trafexa-background-location";
const KEY = "trafexa.tracking.session";
const SEQ = "trafexa.tracking.sequence";
const POSITION_QUEUE = "trafexa.tracking.positions.v1";

type Stored = { assignmentId: string; trackingSessionId: string };
type PendingPosition = {
  trackingSessionId: string;
  sequenceNumber: number;
  longitude: number;
  latitude: number;
  heading?: number;
  speedKmh?: number;
  accuracyM?: number;
  occurredAt: string;
  metadata: Record<string, unknown>;
};

let activeFlush: Promise<number> | null = null;

async function readPendingPositions(): Promise<PendingPosition[]> {
  const raw = await AsyncStorage.getItem(POSITION_QUEUE);
  if (!raw) return [];
  try {
    const parsed: unknown = JSON.parse(raw);
    return Array.isArray(parsed) ? (parsed as PendingPosition[]) : [];
  } catch {
    return [];
  }
}

async function writePendingPositions(positions: PendingPosition[]) {
  await AsyncStorage.setItem(
    POSITION_QUEUE,
    JSON.stringify(positions.slice(-5000)),
  );
}

async function reserveSequenceNumber(): Promise<number> {
  const sequenceNumber = Number((await AsyncStorage.getItem(SEQ)) ?? "0") + 1;
  await AsyncStorage.setItem(SEQ, String(sequenceNumber));
  return sequenceNumber;
}

async function enqueuePosition(
  session: Stored,
  location: Location.LocationObject,
) {
  const queue = await readPendingPositions();
  queue.push({
    trackingSessionId: session.trackingSessionId,
    sequenceNumber: await reserveSequenceNumber(),
    longitude: location.coords.longitude,
    latitude: location.coords.latitude,
    heading: location.coords.heading ?? undefined,
    speedKmh:
      location.coords.speed == null ? undefined : location.coords.speed * 3.6,
    accuracyM: location.coords.accuracy ?? undefined,
    occurredAt: new Date(location.timestamp).toISOString(),
    metadata: { mocked: location.mocked ?? false, background: true },
  });
  await writePendingPositions(queue);
}

async function runPositionFlush(): Promise<number> {
  const queue = await readPendingPositions();
  let sent = 0;
  for (const position of queue) {
    try {
      await apiRequest("/api/v1/tracking/positions", {
        method: "POST",
        body: JSON.stringify(position),
      });
      sent += 1;
      await writePendingPositions(queue.slice(sent));
    } catch (error) {
      console.warn("trafexa_tracking_position_retry", {
        trackingSessionId: position.trackingSessionId,
        sequenceNumber: position.sequenceNumber,
        error: error instanceof Error ? error.message : "unknown_error",
      });
      break;
    }
  }
  return sent;
}

export async function flushTrackingPositions() {
  if (activeFlush) return activeFlush;
  activeFlush = runPositionFlush().finally(() => {
    activeFlush = null;
  });
  return activeFlush;
}

TaskManager.defineTask(TASK, async ({ data, error }) => {
  if (error) {
    console.warn("trafexa_background_location_error", error.message);
    return;
  }
  if (!data) return;
  const stored = await AsyncStorage.getItem(KEY);
  if (!stored) return;
  const session = JSON.parse(stored) as Stored;
  const locations =
    (data as { locations: Location.LocationObject[] }).locations ?? [];
  for (const location of locations) await enqueuePosition(session, location);
  await flushTrackingPositions();
});

export async function startAssignmentTracking(assignmentId: string) {
  const foreground = await Location.requestForegroundPermissionsAsync();
  if (foreground.status !== "granted") return false;
  const background = await Location.requestBackgroundPermissionsAsync();
  const deviceId = await getDeviceId();
  const result = await apiRequest<{ tracking_session_id: string }>(
    "/api/v1/tracking/sessions",
    { method: "POST", body: JSON.stringify({ assignmentId, deviceId }) },
  );
  await AsyncStorage.multiSet([
    [
      KEY,
      JSON.stringify({
        assignmentId,
        trackingSessionId: result.tracking_session_id,
      }),
    ],
    [SEQ, "0"],
  ]);
  await flushTrackingPositions();
  if (
    background.status === "granted" &&
    !(await Location.hasStartedLocationUpdatesAsync(TASK))
  ) {
    await Location.startLocationUpdatesAsync(TASK, {
      accuracy: Location.Accuracy.High,
      activityType: Location.ActivityType.AutomotiveNavigation,
      timeInterval: 15000,
      distanceInterval: 25,
      pausesUpdatesAutomatically: true,
      showsBackgroundLocationIndicator: true,
      foregroundService: {
        notificationTitle: "Trafexa kör aktivt uppdrag",
        notificationBody:
          "Position delas med transportledningen under uppdraget.",
      },
    });
  }
  return true;
}

export async function stopAssignmentTracking() {
  if (await Location.hasStartedLocationUpdatesAsync(TASK))
    await Location.stopLocationUpdatesAsync(TASK);
  await flushTrackingPositions();
  await AsyncStorage.multiRemove([KEY, SEQ]);
}

export async function pendingTrackingPositionCount() {
  return (await readPendingPositions()).length;
}
