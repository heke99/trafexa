export interface ResourceSnapshot {
  resourceId: string;
  driverId: string;
  vehicleId: string;
  available: boolean;
  distanceMeters: number;
  etaSeconds: number;
  priceMinor: number;
  punctualityRate: number;
  acceptanceRate: number;
  co2GramsPerKm: number;
  vehicleType: string;
  capacityKg: number;
  capacityM3: number;
  palletCapacity: number;
  certificates: string[];
  capabilities: string[];
  languages: string[];
}

export interface HardRequirements {
  vehicleType?: string;
  minimumCapacityKg?: number;
  minimumCapacityM3?: number;
  minimumPalletCapacity?: number;
  requiredCertificates?: string[];
  requiredCapabilities?: string[];
  requiredLanguages?: string[];
  maximumDistanceMeters?: number;
}

export interface MatchWeights {
  eta: number;
  price: number;
  punctuality: number;
  acceptanceRate: number;
  co2: number;
}

export interface MatchResult {
  resourceId: string;
  qualified: boolean;
  score: number | null;
  exclusionReasons: string[];
  scoreBreakdown: Record<string, number>;
}

function missing(required: string[] | undefined, actual: string[]): string[] {
  return (required ?? []).filter((value) => !actual.includes(value));
}

function inverseNormalize(value: number, maximum: number): number {
  if (maximum <= 0) return 1;
  return Math.max(0, Math.min(1, 1 - value / maximum));
}

export function evaluateResource(
  resource: ResourceSnapshot,
  requirements: HardRequirements,
  weights: MatchWeights,
  population: ResourceSnapshot[],
): MatchResult {
  const reasons: string[] = [];
  if (!resource.available) reasons.push("resource_not_available");
  if (
    requirements.vehicleType &&
    resource.vehicleType !== requirements.vehicleType
  )
    reasons.push("vehicle_type_mismatch");
  if (
    requirements.minimumCapacityKg &&
    resource.capacityKg < requirements.minimumCapacityKg
  )
    reasons.push("insufficient_weight_capacity");
  if (
    requirements.minimumCapacityM3 &&
    resource.capacityM3 < requirements.minimumCapacityM3
  )
    reasons.push("insufficient_volume_capacity");
  if (
    requirements.minimumPalletCapacity &&
    resource.palletCapacity < requirements.minimumPalletCapacity
  )
    reasons.push("insufficient_pallet_capacity");
  if (
    requirements.maximumDistanceMeters &&
    resource.distanceMeters > requirements.maximumDistanceMeters
  )
    reasons.push("outside_dispatch_radius");
  for (const value of missing(
    requirements.requiredCertificates,
    resource.certificates,
  ))
    reasons.push(`missing_certificate:${value}`);
  for (const value of missing(
    requirements.requiredCapabilities,
    resource.capabilities,
  ))
    reasons.push(`missing_capability:${value}`);
  for (const value of missing(
    requirements.requiredLanguages,
    resource.languages,
  ))
    reasons.push(`missing_language:${value}`);

  if (reasons.length > 0)
    return {
      resourceId: resource.resourceId,
      qualified: false,
      score: null,
      exclusionReasons: reasons,
      scoreBreakdown: {},
    };

  const maximumEta = Math.max(...population.map((item) => item.etaSeconds), 1);
  const maximumPrice = Math.max(
    ...population.map((item) => item.priceMinor),
    1,
  );
  const maximumCo2 = Math.max(
    ...population.map((item) => item.co2GramsPerKm),
    1,
  );
  const scoreBreakdown = {
    eta: inverseNormalize(resource.etaSeconds, maximumEta) * weights.eta,
    price: inverseNormalize(resource.priceMinor, maximumPrice) * weights.price,
    punctuality: resource.punctualityRate * weights.punctuality,
    acceptanceRate: resource.acceptanceRate * weights.acceptanceRate,
    co2: inverseNormalize(resource.co2GramsPerKm, maximumCo2) * weights.co2,
  };
  const score = Object.values(scoreBreakdown).reduce(
    (total, value) => total + value,
    0,
  );
  return {
    resourceId: resource.resourceId,
    qualified: true,
    score,
    exclusionReasons: [],
    scoreBreakdown,
  };
}

export function matchResources(
  resources: ResourceSnapshot[],
  requirements: HardRequirements,
  weights: MatchWeights,
): MatchResult[] {
  return resources
    .map((resource) =>
      evaluateResource(resource, requirements, weights, resources),
    )
    .sort((left, right) => {
      if (left.qualified !== right.qualified) return left.qualified ? -1 : 1;
      return (
        (right.score ?? -1) - (left.score ?? -1) ||
        left.resourceId.localeCompare(right.resourceId)
      );
    });
}
