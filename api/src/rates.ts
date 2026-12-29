export type Service = 'sakay' | 'pabili' | 'padala';

/**
 * Rates from the GelloRide team. Keep in step with lib/core/config.dart.
 *  - base covers the first `includedKm`; after that every started `stepKm`
 *    adds `perStep` (P10 per km for all three).
 *  - serviceFee is added to every trip; Pabili pays it once per shop.
 */
export const RATES: Record<Service, { base: number; includedKm: number; stepKm: number; perStep: number; serviceFee: number; perStore: boolean }> = {
  sakay: { base: 50, includedKm: 2, stepKm: 1, perStep: 10, serviceFee: 10, perStore: false },
  pabili: { base: 40, includedKm: 2, stepKm: 1, perStep: 10, serviceFee: 10, perStore: true },
  padala: { base: 40, includedKm: 2, stepKm: 1, perStep: 10, serviceFee: 10, perStore: false },
};

export const isService = (s: unknown): s is Service =>
  typeof s === 'string' && s in RATES;

/** Whole pesos. Distance past the included km counts in whole steps (rounded up). */
export function fareFor(service: Service, km: number, stores = 1): number {
  const r = RATES[service];
  const extra = km > r.includedKm ? km - r.includedKm : 0;
  const steps = Math.ceil(extra / r.stepKm - 1e-6);
  const fee = r.serviceFee * (r.perStore ? Math.max(1, stores) : 1);
  return r.base + steps * r.perStep + fee;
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

/** Part of the fare that is the GelloRide service fee (shown on the receipt, kept by the company). */
export function serviceFeeFor(service: Service, stores = 1): number {
  const x = RATES[service];
  return x.serviceFee * (x.perStore ? Math.max(1, stores) : 1);
}

/** GelloRide takes this percent of a rider's weekly income (fares without the service fee). */
/**
 * GelloRide's share of rider income, in percent. 0 during the pilot: riders hand over only the P10 service fee
 * per booking. Set ADMIN_FEE_PCT=18 on the server to start the 18% share.
 */
export const adminFeePct = () => Number(process.env.ADMIN_FEE_PCT) || 0;

/** One rider's week: what was collected, what is the rider's income, what the rider owes GelloRide. */
/**
 * Pilot promo: passengers get 18% off their first 3 trips. It runs while GelloRide takes no share
 * (ADMIN_FEE_PCT unset or 0): the rider gives the discount instead of the 18% share and remits only the
 * service fee, so it ends by itself when the share is turned on. No peso cap (PROMO_MAX is what older apps read).
 */
export const PROMO_TRIPS = 3;
export const PROMO_PCT = 18;
export const PROMO_MAX = 1_000_000;
export const promoActive = () => adminFeePct() === 0;
export const promoDiscount = (gross: number) => Math.round((gross * PROMO_PCT) / 100);

/**
 * `fares` is the cash the rider collected (after any promo), so the rider's income and what the rider hands
 * over are worked out from it. `promoGiven` is only shown, so admins can see what the promo cost.
 * `discounts` stays 0: older apps add it to the rider's earnings.
 */
export function weekTotals(trips: number, fares: number, serviceFees: number, promoGiven = 0) {
  const income = fares - serviceFees;
  const adminFee = Math.round((income * adminFeePct()) / 100);
  return {
    trips,
    fares,
    serviceFees,
    income,
    adminFee,
    keep: income - adminFee,
    owes: serviceFees + adminFee,
    discounts: 0,
    promoGiven,
  };
}

/** Monday of the week (Philippine time) as YYYY-MM-DD; `back` goes that many weeks earlier. */
export function weekStart(back = 0, now = Date.now()): string {
  const d = new Date(now + 8 * 3600_000);
  const dow = (d.getUTCDay() + 6) % 7; // Monday = 0
  d.setUTCDate(d.getUTCDate() - dow - back * 7);
  return d.toISOString().slice(0, 10);
}

export type Period = 'day' | 'week' | 'month';
export const isPeriod = (p: unknown): p is Period => p === 'day' || p === 'week' || p === 'month';
/** SQL length of one period. */
export const PERIOD_LENGTH: Record<Period, string> = { day: '1 day', week: '7 days', month: '1 month' };

/** First day (Philippine time, YYYY-MM-DD) of the day, week (Monday) or month; `back` goes that many periods earlier. */
export function periodStart(period: Period, back = 0, now = Date.now()): string {
  const d = new Date(now + 8 * 3600_000);
  if (period === 'week') return weekStart(back, now);
  if (period === 'day') {
    d.setUTCDate(d.getUTCDate() - back);
    return d.toISOString().slice(0, 10);
  }
  const m = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth() - back, 1));
  return m.toISOString().slice(0, 10);
}
