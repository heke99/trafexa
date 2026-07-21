import { z } from "zod";

export const assignmentEventSchema = z.object({
  eventType: z.enum([
    "en_route_to_pickup",
    "arrived_at_pickup",
    "loading",
    "loaded",
    "en_route_to_delivery",
    "arrived_at_delivery",
    "unloading",
    "delivered",
    "proof_of_delivery_submitted",
    "delivery_failed",
    "returned",
    "partially_completed",
  ]),
  clientEventId: z.string().min(8).max(200),
  deviceId: z.string().min(3).max(200),
  sequenceNumber: z.number().int().positive(),
  occurredAtDevice: z.string().datetime({ offset: true }),
  payloadVersion: z.number().int().positive(),
  payload: z.record(z.string(), z.unknown()).default({}),
});

export type AssignmentEventInput = z.infer<typeof assignmentEventSchema>;
