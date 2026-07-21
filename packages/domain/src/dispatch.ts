export const dispatchStrategies = [
  "direct_assignment",
  "first_valid_acceptance",
  "sequential_offer",
  "wave_broadcast",
  "best_score_automatic",
  "carrier_accepts_then_assigns_driver",
  "lowest_valid_bid",
  "manual_selection",
  "scheduled_route_assignment",
] as const;

export type DispatchStrategy = (typeof dispatchStrategies)[number];

export interface QualificationReason {
  code: string;
  passed: boolean;
  actual?: string | number | boolean;
  required?: string | number | boolean;
}

export interface RankedCandidate {
  resourceId: string;
  qualified: boolean;
  score: number | null;
  reasons: QualificationReason[];
}

export interface RankingWeights {
  eta: number;
  price: number;
  punctuality: number;
  acceptanceRate: number;
  co2: number;
}

export function validateWeights(weights: RankingWeights): boolean {
  const sum = Object.values(weights).reduce((total, value) => total + value, 0);
  return (
    Math.abs(sum - 1) < 0.000001 &&
    Object.values(weights).every((value) => value >= 0)
  );
}
