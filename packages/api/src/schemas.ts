import { z } from "zod";

export const uuidSchema = z.string().uuid();
export const currencySchema = z.string().regex(/^[A-Z]{3}$/);

export const locationInputSchema = z.object({
  name: z.string().min(1).max(200),
  addressLine1: z.string().min(1).max(200),
  addressLine2: z.string().max(200).optional(),
  postalCode: z.string().min(1).max(32),
  city: z.string().min(1).max(120),
  countryCode: z.string().length(2).toUpperCase(),
  timezone: z.string().min(1),
  latitude: z.number().min(-90).max(90).optional(),
  longitude: z.number().min(-180).max(180).optional(),
});

export const stopInputSchema = z
  .object({
    type: z.enum(["pickup", "delivery", "service", "depot", "break"]),
    sequence: z.number().int().positive(),
    location: locationInputSchema,
    windowStart: z.string().datetime({ offset: true }).optional(),
    windowEnd: z.string().datetime({ offset: true }).optional(),
    serviceMinutes: z.number().int().nonnegative().default(0),
    instructions: z.string().max(4000).optional(),
  })
  .superRefine((value, context) => {
    if (
      value.windowStart &&
      value.windowEnd &&
      Date.parse(value.windowStart) > Date.parse(value.windowEnd)
    ) {
      context.addIssue({
        code: "custom",
        message: "window_start_after_end",
        path: ["windowEnd"],
      });
    }
  });

export const createTransportOrderSchema = z.object({
  externalReference: z.string().max(120).optional(),
  customerId: uuidSchema,
  transportType: z.string().min(1).max(80),
  serviceLevel: z.string().min(1).max(80).default("standard"),
  priority: z.number().int().min(0).max(100).default(50),
  currency: currencySchema.default("SEK"),
  stops: z.array(stopInputSchema).min(2),
  requirements: z.record(z.string(), z.unknown()).default({}),
  metadata: z.record(z.string(), z.unknown()).default({}),
});

export const acceptOfferSchema = z.object({
  expectedVersion: z.number().int().nonnegative(),
  deviceRequestId: z.string().min(8).max(200),
});

export type CreateTransportOrderInput = z.infer<
  typeof createTransportOrderSchema
>;
export type AcceptOfferInput = z.infer<typeof acceptOfferSchema>;

export const paginationSchema = z.object({
  limit: z.coerce.number().int().min(1).max(100).default(50),
  offset: z.coerce.number().int().min(0).default(0),
  status: z.string().min(1).max(80).optional(),
});

export const patchTransportOrderSchema = z
  .object({
    expectedVersion: z.number().int().nonnegative(),
    serviceLevel: z.string().min(1).max(80).optional(),
    priority: z.number().int().min(0).max(100).optional(),
    metadata: z.record(z.string(), z.unknown()).optional(),
  })
  .refine(
    (value) =>
      value.serviceLevel !== undefined ||
      value.priority !== undefined ||
      value.metadata !== undefined,
    {
      message: "at_least_one_change_required",
    },
  );

export const cancelTransportOrderSchema = z.object({
  expectedVersion: z.number().int().nonnegative(),
  reasonCode: z.string().min(3).max(120),
});

export const startDispatchSchema = z.object({
  expectedVersion: z.number().int().nonnegative(),
  policyVersionId: uuidSchema.optional(),
});

export const rejectOfferSchema = z.object({
  reasonCode: z.string().min(2).max(120),
  deviceRequestId: z.string().min(8).max(200),
});

export const incidentSchema = z.object({
  incidentType: z.string().min(2).max(80),
  severity: z.enum(["low", "medium", "high", "critical"]),
  description: z.string().min(1).max(4000),
  locale: z.string().min(2).max(20).default("sv-SE"),
  occurredAt: z.string().datetime({ offset: true }).optional(),
});

export const prepareDocumentSchema = z.object({
  documentType: z.string().min(2).max(80),
  filename: z.string().min(1).max(255),
  mimeType: z.string().min(3).max(160),
  sizeBytes: z.number().int().positive().max(52_428_800),
  checksumSha256: z.string().regex(/^[0-9a-f]{64}$/),
});

export const finalizeDocumentSchema = z.object({
  documentVersionId: uuidSchema,
});

export const proofOfDeliverySchema = z.object({
  recipientName: z.string().min(1).max(200),
  signatureDocumentId: uuidSchema.optional(),
  documentIds: z.array(uuidSchema).min(1).max(20),
  latitude: z.number().min(-90).max(90).optional(),
  longitude: z.number().min(-180).max(180).optional(),
  deliveredAt: z.string().datetime({ offset: true }),
  notes: z.string().max(4000).optional(),
  barcodeValue: z.string().max(200).optional(),
  exceptionCode: z.string().max(120).optional(),
});

export const webhookSubscriptionSchema = z.object({
  url: z.string().url().startsWith("https://"),
  eventTypes: z.array(z.string().min(3).max(120)).min(1).max(100),
  secret: z.string().min(32).max(512),
  timeoutMs: z.number().int().min(1000).max(30000).default(10000),
});

export const registerDeviceSchema = z.object({
  deviceId: z.string().min(8).max(200),
  platform: z.enum(["ios", "android", "web"]),
  pushToken: z.string().max(1000).optional(),
  appVersion: z.string().max(80).optional(),
  locale: z.string().max(20).optional(),
  timezone: z.string().max(80).optional(),
});

export const startTrackingSessionSchema = z.object({
  assignmentId: uuidSchema,
  deviceId: z.string().min(8).max(200),
});

export const driverPositionSchema = z.object({
  trackingSessionId: uuidSchema,
  sequenceNumber: z.number().int().positive(),
  longitude: z.number().min(-180).max(180),
  latitude: z.number().min(-90).max(90),
  heading: z.number().int().min(0).max(359).optional(),
  speedKmh: z.number().min(0).max(300).optional(),
  accuracyM: z.number().min(0).max(5000).optional(),
  occurredAt: z.string().datetime({ offset: true }),
  metadata: z.record(z.string(), z.unknown()).default({}),
});

export const apiKeyCreateSchema = z.object({
  name: z.string().min(2).max(120),
  scopes: z.array(z.string().min(1).max(120)).min(1).max(50),
  rateLimitPerMinute: z.number().int().min(10).max(10000).default(600),
  expiresAt: z.string().datetime({ offset: true }).optional(),
});

export const driverAvailabilitySchema = z.object({
  status: z.enum(["available", "busy", "offline", "break"]),
  availableUntil: z.string().datetime({ offset: true }).optional(),
});

export const assignmentEventTypeSchema = z.enum([
  "en_route_to_pickup",
  "arrived_at_pickup",
  "loading",
  "loaded",
  "en_route_to_delivery",
  "arrived_at_delivery",
  "unloading",
  "delivered",
  "delivery_failed",
]);

export const assignmentEventCommandSchema = z.object({
  clientEventId: z.string().min(8).max(200),
  eventType: assignmentEventTypeSchema,
  deviceId: z.string().min(8).max(200),
  stopId: uuidSchema.nullable().default(null),
  sequenceNumber: z.number().int().positive(),
  occurredAtDevice: z.string().datetime({ offset: true }),
  expectedAssignmentVersion: z.number().int().positive(),
  payloadSchemaVersion: z.number().int().positive().default(1),
  payload: z.record(z.string(), z.unknown()).default({}),
});

export const transportTransitionSchema = z.object({
  expectedVersion: z.number().int().nonnegative(),
});

export const completeAssignmentSchema = z.object({
  expectedAssignmentVersion: z.number().int().positive(),
});
