// MUST match `rates` in lib/core/config.dart. A test checks that they agree.
const RATES = {
  sakay: { base: 40, includedKm: 2, perKm: 10, serviceFee: 0 },
  pabili: { base: 40, includedKm: 2, perKm: 10, serviceFee: 30 },
  padala: { base: 50, includedKm: 2, perKm: 10, serviceFee: 0 },
};

/** Whole pesos, rounded up. Same formula as the app. */
function fareFor(service, km) {
  const r = RATES[service];
  if (!r) return null;
  const extra = km > r.includedKm ? km - r.includedKm : 0;
  return Math.ceil(r.base + extra * r.perKm + r.serviceFee - 1e-6);
}

module.exports = { RATES, fareFor };
