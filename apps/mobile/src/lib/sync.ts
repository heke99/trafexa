import { apiRequest, TrafexaApiError } from "./api";
import {
  getSyncableEvents,
  pruneSyncedEvents,
  rebaseFollowingEvents,
  updateEvent,
} from "./offline-queue";

type AssignmentEventResult = {
  accepted: boolean;
  reason?: string;
  assignment_version?: number;
  current_assignment_version?: number;
};

let activeSync: Promise<{ accepted: number; rejected: number; retrying: number }> | null = null;

async function runSync(): Promise<{ accepted: number; rejected: number; retrying: number }> {
  const events = await getSyncableEvents();
  const blockedAssignments = new Set<string>();
  let accepted = 0;
  let rejected = 0;
  let retrying = 0;

  for (const event of events) {
    if (blockedAssignments.has(event.assignmentId)) continue;
    await updateEvent(event.clientEventId, { syncStatus: "syncing" });
    try {
      const result = await apiRequest<AssignmentEventResult>(
        `/api/v1/assignments/${event.assignmentId}/status-events`,
        {
          method: "POST",
          body: JSON.stringify({
            clientEventId: event.clientEventId,
            eventType: event.eventType,
            deviceId: event.deviceId,
            stopId: event.stopId,
            sequenceNumber: event.sequenceNumber,
            occurredAtDevice: event.occurredAtDevice,
            expectedAssignmentVersion: event.expectedAssignmentVersion,
            payloadSchemaVersion: event.payloadSchemaVersion,
            payload: event.payload,
          }),
        },
      );
      if (result.accepted) {
        await updateEvent(event.clientEventId, {
          syncStatus: "accepted",
          receivedAtServer: new Date().toISOString(),
          lastErrorCode: null,
          serverReason: null,
        });
        if (typeof result.assignment_version === "number") {
          await rebaseFollowingEvents(
            event.assignmentId,
            event.sequenceNumber,
            result.assignment_version,
          );
        }
        accepted += 1;
      } else {
        await updateEvent(event.clientEventId, {
          syncStatus: "business_rejected",
          lastErrorCode: result.reason ?? "business_rejected",
          serverReason: result.reason ?? "business_rejected",
        });
        blockedAssignments.add(event.assignmentId);
        rejected += 1;
      }
    } catch (error) {
      const retryable =
        !(error instanceof TrafexaApiError) ||
        error.status === 408 ||
        error.status === 429 ||
        error.status >= 500;
      const retryCount = event.retryCount + 1;
      if (retryable && retryCount < 12) {
        const delay = Math.min(3600, Math.pow(2, retryCount) * 5);
        await updateEvent(event.clientEventId, {
          syncStatus: "retrying",
          retryCount,
          nextRetryAt: new Date(Date.now() + delay * 1000).toISOString(),
          lastErrorCode:
            error instanceof TrafexaApiError ? error.code : "network_error",
        });
        retrying += 1;
      } else {
        await updateEvent(event.clientEventId, {
          syncStatus: retryable ? "dead_letter" : "business_rejected",
          retryCount,
          lastErrorCode:
            error instanceof TrafexaApiError ? error.code : "network_error",
        });
        rejected += 1;
      }
      blockedAssignments.add(event.assignmentId);
    }
  }
  await pruneSyncedEvents();
  return { accepted, rejected, retrying };
}

export async function syncOfflineEvents() {
  if (activeSync) return activeSync;
  activeSync = runSync().finally(() => {
    activeSync = null;
  });
  return activeSync;
}
