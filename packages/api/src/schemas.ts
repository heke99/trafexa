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
  longitude: z.number().min(-180).max(180).optional()
});

export const stopInputSchema = z.object({
  type: z.enum(["pickup", "delivery", "service", "depot", "break"]),
  sequence: z.number().int().positive(),
  location: locationInputSchema,
  windowStart: z.string().datetime({ offset: true }).optional(),
  windowEnd: z.string().datetime({ offset: true }).optional(),
  serviceMinutes: z.number().int().nonnegative().default(0),
  instructions: z.string().max(4000).optional()
}).superRefine((value, context) => {
  if (value.windowStart && value.windowEnd && Date.parse(value.windowStart) > Date.parse(value.windowEnd)) {
    context.addIssue({ code: "custom", message: "window_start_after_end", path: ["windowEnd"] });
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
  metadata: z.record(z.string(), z.unknown()).default({})
});

export const acceptOfferSchema = z.object({
  expectedVersion: z.number().int().nonnegative(),
  deviceRequestId: z.string().min(8).max(200)
});

export type CreateTransportOrderInput = z.infer<typeof createTransportOrderSchema>;
export type AcceptOfferInput = z.infer<typeof acceptOfferSchema>;
