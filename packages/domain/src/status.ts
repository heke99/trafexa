export const transportStatuses = [
  "draft",
  "confirmed",
  "ready_for_dispatch",
  "dispatching",
  "assigned",
  "accepted",
  "en_route_to_pickup",
  "arrived_at_pickup",
  "loading",
  "loaded",
  "en_route_to_delivery",
  "arrived_at_delivery",
  "unloading",
  "delivered",
  "proof_of_delivery_submitted",
  "completed",
  "cancelled",
  "failed",
  "delivery_failed",
  "returned",
  "partially_completed",
] as const;

export type TransportStatus = (typeof transportStatuses)[number];

const terminalStatuses = new Set<TransportStatus>([
  "completed",
  "cancelled",
  "failed",
  "delivery_failed",
  "returned",
  "partially_completed",
]);

export const allowedTransitions: Readonly<
  Record<TransportStatus, readonly TransportStatus[]>
> = {
  draft: ["confirmed", "cancelled"],
  confirmed: ["ready_for_dispatch", "cancelled"],
  ready_for_dispatch: ["dispatching", "cancelled"],
  dispatching: ["assigned", "ready_for_dispatch", "cancelled", "failed"],
  assigned: ["accepted", "dispatching", "cancelled"],
  accepted: ["en_route_to_pickup", "cancelled"],
  en_route_to_pickup: ["arrived_at_pickup", "failed", "cancelled"],
  arrived_at_pickup: ["loading", "failed", "cancelled"],
  loading: ["loaded", "failed", "cancelled"],
  loaded: ["en_route_to_delivery", "returned", "failed"],
  en_route_to_delivery: ["arrived_at_delivery", "delivery_failed", "returned"],
  arrived_at_delivery: ["unloading", "delivery_failed", "returned"],
  unloading: ["delivered", "partially_completed", "delivery_failed"],
  delivered: ["proof_of_delivery_submitted", "completed"],
  proof_of_delivery_submitted: ["completed"],
  completed: [],
  cancelled: [],
  failed: [],
  delivery_failed: ["returned", "partially_completed"],
  returned: ["completed"],
  partially_completed: ["proof_of_delivery_submitted", "completed"],
};

export function canTransition(
  from: TransportStatus,
  to: TransportStatus,
): boolean {
  return allowedTransitions[from].includes(to);
}

export function isTerminalStatus(status: TransportStatus): boolean {
  return terminalStatuses.has(status);
}
