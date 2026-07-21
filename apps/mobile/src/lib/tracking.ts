import AsyncStorage from "@react-native-async-storage/async-storage";
import * as Location from "expo-location";
import * as TaskManager from "expo-task-manager";
import { apiRequest } from "./api";
import { getDeviceId } from "./session";

const TASK = "trafexa-background-location";
const KEY = "trafexa.tracking.session";
const SEQ = "trafexa.tracking.sequence";
type Stored = { assignmentId: string; trackingSessionId: string };
TaskManager.defineTask(TASK, async ({ data, error }) => {
  if (error || !data) return;
  const stored = await AsyncStorage.getItem(KEY);
  if (!stored) return;
  const session = JSON.parse(stored) as Stored;
  const locations =
    (data as { locations: Location.LocationObject[] }).locations ?? [];
  for (const location of locations) {
    try {
      const seq = Number((await AsyncStorage.getItem(SEQ)) ?? "0") + 1;
      await apiRequest("/api/v1/tracking/positions", {
        method: "POST",
        body: JSON.stringify({
          trackingSessionId: session.trackingSessionId,
          sequenceNumber: seq,
          longitude: location.coords.longitude,
          latitude: location.coords.latitude,
          heading: location.coords.heading ?? undefined,
          speedKmh:
            location.coords.speed == null
              ? undefined
              : location.coords.speed * 3.6,
          accuracyM: location.coords.accuracy ?? undefined,
          occurredAt: new Date(location.timestamp).toISOString(),
          metadata: { mocked: location.mocked ?? false, background: true },
        }),
      });
      await AsyncStorage.setItem(SEQ, String(seq));
    } catch {
      /* background delivery is best effort; server truth is refreshed */
    }
  }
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
  await AsyncStorage.multiRemove([KEY, SEQ]);
}
