const crypto = require('node:crypto');

/**
 * Checks the Paymongo-Signature header: "t=...,te=...,li=...".
 * Signed text is `${t}.${rawBody}`, HMAC-SHA256 with the webhook secret.
 * `te` is used for test-mode events and `li` for live-mode events.
 */
function verifySignature(rawBody, header, secret, nowSeconds, toleranceSeconds = 600) {
  if (!header || !secret) return false;
  const parts = {};
  for (const piece of String(header).split(',')) {
    const i = piece.indexOf('=');
    if (i > 0) parts[piece.slice(0, i).trim()] = piece.slice(i + 1).trim();
  }
  const t = parts.t;
  if (!t || !/^\d+$/.test(t)) return false;
  if (Math.abs(nowSeconds - Number(t)) > toleranceSeconds) return false;
  const expected = crypto
    .createHmac('sha256', secret)
    .update(`${t}.${rawBody}`)
    .digest('hex');
  return [parts.te, parts.li].some((sig) => {
    if (!sig || sig.length !== expected.length) return false;
    return crypto.timingSafeEqual(Buffer.from(sig), Buffer.from(expected));
  });
}

const attrs = (x) => (x && x.attributes ? x.attributes : x) || {};

/**
 * Reads a "checkout session paid" webhook. Returns
 * { bookingId, sessionId, amount } (amount in centavos) or null.
 * Written to accept both the v1 and v2 payload nesting.
 */
function readPaidEvent(body) {
  if (!JSON.stringify(body || {}).includes('checkout_session.payment.paid')) {
    return null;
  }
  const candidates = [body?.data?.attributes?.data, body?.data?.data, body?.data];
  const session = candidates.find(
    (c) => c && typeof c.id === 'string' && c.id.startsWith('cs_'),
  );
  if (!session) return null;
  const a = attrs(session);
  const bookingId = a.reference_number || a.metadata?.booking_id;
  const paid = (a.payments || []).map(attrs).find((p) => p.status === 'paid');
  if (!bookingId || !paid) return null;
  return { bookingId, sessionId: session.id, amount: Number(paid.amount) };
}

module.exports = { verifySignature, readPaidEvent };
