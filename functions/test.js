const test = require('node:test');
const assert = require('node:assert');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { fareFor, RATES } = require('./rates');
const { verifySignature, readPaidEvent } = require('./lib');

const sign = (t, body, secret) =>
  crypto.createHmac('sha256', secret).update(`${t}.${body}`).digest('hex');

test('fare matches the app formula', () => {
  assert.strictEqual(fareFor('sakay', 0), 40);
  assert.strictEqual(fareFor('sakay', 5), 70);
  assert.strictEqual(fareFor('sakay', 2.01), 41);
  assert.strictEqual(fareFor('pabili', 2), 70);
  assert.strictEqual(fareFor('padala', 3), 60);
  assert.strictEqual(fareFor('nope', 3), null);
});

test('server rates equal the rates in the app config', () => {
  const dart = fs.readFileSync(path.join(__dirname, '../lib/core/config.dart'), 'utf8');
  for (const [service, r] of Object.entries(RATES)) {
    const m = dart.match(new RegExp(`Service\\.${service}:\\s*Rate\\(([^)]*)\\)`));
    assert.ok(m, `no ${service} rate in config.dart`);
    const num = (k) => Number(m[1].match(new RegExp(`${k}:\\s*([\\d.]+)`))[1]);
    assert.deepStrictEqual(
      { base: num('base'), includedKm: num('includedKm'), perKm: num('perKm'), serviceFee: num('serviceFee') },
      r,
      `${service} rates differ between config.dart and functions/rates.js`,
    );
  }
});

test('webhook signature', () => {
  const body = '{"a":1}', secret = 'whsk_test', t = '1000000000';
  const good = sign(t, body, secret);
  assert.ok(verifySignature(body, `t=${t},te=${good},li=`, secret, 1000000100));
  assert.ok(verifySignature(body, `t=${t},te=,li=${good}`, secret, 1000000100));
  assert.ok(!verifySignature(body + ' ', `t=${t},te=${good},li=`, secret, 1000000100));
  assert.ok(!verifySignature(body, `t=${t},te=${good},li=`, 'other', 1000000100));
  assert.ok(!verifySignature(body, `t=${t},te=${good},li=`, secret, 1000009999));
  assert.ok(!verifySignature(body, `t=${t},te=,li=`, secret, 1000000100));
  assert.ok(!verifySignature(body, undefined, secret, 1000000100));
});

const session = {
  id: 'cs_123',
  attributes: {
    reference_number: 'B1',
    payments: [{ attributes: { status: 'paid', amount: 7000 } }],
  },
};

test('reads a paid event in both payload shapes', () => {
  const type = 'checkout_session.payment.paid';
  const v1 = { data: { attributes: { type, data: session } } };
  const v2 = { event_type: 'send.webhook', data: { type, data: session } };
  for (const body of [v1, v2]) {
    assert.deepStrictEqual(readPaidEvent(body), { bookingId: 'B1', sessionId: 'cs_123', amount: 7000 });
  }
});

test('ignores other events and unpaid sessions', () => {
  assert.strictEqual(readPaidEvent({ data: { attributes: { type: 'payment.failed' } } }), null);
  const unpaid = { id: 'cs_1', attributes: { reference_number: 'B1', payments: [{ attributes: { status: 'pending', amount: 1 } }] } };
  assert.strictEqual(readPaidEvent({ data: { attributes: { type: 'checkout_session.payment.paid', data: unpaid } } }), null);
});
