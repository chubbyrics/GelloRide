export type Service = 'sakay' | 'pabili' | 'padala';

/** SAMPLE PRICES ONLY. Replace with the real rates before launch. */
export const RATES: Record<Service, { base: number; includedKm: number; perKm: number; serviceFee: number }> = {
  sakay: { base: 40, includedKm: 2, perKm: 10, serviceFee: 0 },
  pabili: { base: 40, includedKm: 2, perKm: 10, serviceFee: 30 },
  padala: { base: 50, includedKm: 2, perKm: 10, serviceFee: 0 },
};

export const isService = (s: unknown): s is Service =>
  typeof s === 'string' && s in RATES;

/** Whole pesos, rounded up. Same formula as the mobile apps. */
export function fareFor(service: Service, km: number): number {
  const r = RATES[service];
  const extra = km > r.includedKm ? km - r.includedKm : 0;
  return Math.ceil(r.base + extra * r.perKm + r.serviceFee - 1e-6);
}

/** Straight-line distance in km. */
export function haversineKm(aLat: number, aLng: number, bLat: number, bLng: number): number {
  const rad = (d: number) => (d * Math.PI) / 180;
  const h =
    Math.sin(rad(bLat - aLat) / 2) ** 2 +
    Math.cos(rad(aLat)) * Math.cos(rad(bLat)) * Math.sin(rad(bLng - aLng) / 2) ** 2;
  return 12742 * Math.asin(Math.sqrt(h));
}

/**
 * The phone sends the road distance. The server never trusts it fully:
 * it cannot be shorter than the straight line, and cannot be wildly longer.
 */
export function billableKm(claimed: number, straight: number): number {
  const lo = straight;
  const hi = straight * 3 + 1;
  return Math.min(Math.max(claimed, lo), hi);
}
