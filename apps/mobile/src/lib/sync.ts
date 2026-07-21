import { apiRequest, TrafexaApiError } from "./api";
import {
  getSyncableEvents,
  pruneSyncedEvents,
  updateEvent,
} from "./offline-queue";

export async function syncOfflineEvents(): Promise<{
  accepted: number;
  rejected: number;
  retrying: number;
}> {
  const events = await getSyncableEvents();
  let accepted = 0,
    rejected = 0,
    retrying = 0;
  for (const event of events) {
    await updateEvent(event.clientEventId, { syncStatus: "syncing" });
    try {
      const result = await apiRequest<{ accepted: boolean; reason?: string }>(
        `/api/v1/assignments/${event.assignmentId}/status-events`,
        {
          method: "POST",
          body: JSON.stringify({
            clientEventId: event.clientEventId,
            eventType: event.eventType,
            toStatus: event.toStatus,
            sequenceNumber: event.sequenceNumber,
            occurredAtDevice: event.occurredAtDevice,
            expectedTransportVersion: event.expectedTransportVersion,
            payload: { ...event.payload, deviceId: event.deviceId },
          }),
        },
      );
      if (result.accepted) {
        await updateEvent(event.clientEventId, {
          syncStatus: "accepted",
          receivedAtServer: new Date().toISOString(),
          lastErrorCode: null,
        });
        accepted++;
      } else {
        await updateEvent(event.clientEventId, {
          syncStatus: "business_rejected",
          lastErrorCode: result.reason ?? "business_rejected",
        });
        rejected++;
      }
    } catch (error) {
      const retryable =
        !(error instanceof TrafexaApiError) ||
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
        retrying++;
      } else {
        await updateEvent(event.clientEventId, {
          syncStatus: retryable ? "dead_letter" : "business_rejected",
          retryCount,
          lastErrorCode:
            error instanceof TrafexaApiError ? error.code : "network_error",
        });
        rejected++;
      }
    }
  }
  await pruneSyncedEvents();
  return { accepted, rejected, retrying };
}
