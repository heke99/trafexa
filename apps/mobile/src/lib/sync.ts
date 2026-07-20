import { supabase } from "./supabase";
import { getPendingEvents, markEvent, pruneSyncedEvents } from "./offline-queue";

export async function syncOfflineEvents(): Promise<{ accepted: number; rejected: number }> {
  const events = await getPendingEvents();
  let accepted = 0;
  let rejected = 0;

  for (const event of events.sort((a, b) => a.sequence_number - b.sequence_number)) {
    await markEvent(event.client_event_id, "syncing");
    const { data, error } = await supabase.schema("dispatch").rpc("submit_assignment_event", {
      p_assignment_id: event.assignment_id,
      p_event_type: event.event_type,
      p_client_event_id: event.client_event_id,
      p_device_id: event.device_id,
      p_sequence_number: event.sequence_number,
      p_occurred_at_device: event.occurred_at_device,
      p_payload_version: event.payload_version,
      p_payload: event.payload
    });
    if (error || !data?.accepted) {
      await markEvent(event.client_event_id, "rejected");
      rejected += 1;
    } else {
      await markEvent(event.client_event_id, "accepted");
      accepted += 1;
    }
  }
  await pruneSyncedEvents();
  return { accepted, rejected };
}
