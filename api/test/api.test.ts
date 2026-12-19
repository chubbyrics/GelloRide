import 'reflect-metadata';
import * as assert from 'node:assert/strict';
import * as crypto from 'node:crypto';
import { after, before, describe, it } from 'node:test';
import { PGlite } from '@electric-sql/pglite';
import { NestFactory } from '@nestjs/core';
import { AppModule } from '../src/app.module';
import { Db } from '../src/db';
import { migrate, seedAdmin } from '../src/migrate';
import { fareFor } from '../src/rates';

const WH = 'whsec_test';
const config: any = { jwtSecret: 'x'.repeat(40), paymongoWebhookSecret: WH, publicUrl: 'http://x' };
let app: any;
let base = '';
let lite: PGlite;

async function call(method: string, path: string, body?: unknown, token?: string, headers: Record<string, string> = {}) {
  const res = await fetch(base + path, {
    method,
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}), ...headers },
    body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body),
  });
  const json: any = await res.json().catch(() => null);
  return { status: res.status, json };
}

const pickup = { label: 'Maasin Plaza', lat: 10.1325, lng: 124.8369 };
const drop = { label: 'Maasin Hospital', lat: 10.1500, lng: 124.8500 };

describe('GelloRide API on Postgres', () => {
  let admin = '', cust = '', other = '', driver = '', driverId = '', bookingId = '';

  before(async () => {
    lite = new PGlite();
    const db: Db = { query: (s, p) => lite.query(s, p as any[]) as any, exec: async (s) => { await lite.exec(s); } };
    await migrate(db);
    await seedAdmin(db, 'admin@gelloride.test', 'adminpass123');
    app = await NestFactory.create(
      AppModule.register(db, config),
      { rawBody: true, logger: false },
    );
    await app.listen(0);
    base = (await app.getUrl()).replace('[::1]', 'localhost');
    admin = (await call('POST', '/auth/login', { email: 'admin@gelloride.test', password: 'adminpass123' })).json.token;
    cust = (await call('POST', '/auth/register', { email: 'c@x.ph', name: 'Cust', password: 'password1' })).json.token;
    other = (await call('POST', '/auth/register', { email: 'o@x.ph', name: 'Other', password: 'password1' })).json.token;
    const d = (await call('POST', '/auth/register-driver', { email: 'd@x.ph', name: 'Drv', password: 'password1', phone: '0917', plate: 'ABC123' })).json;
    driver = d.token;
    driverId = d.user.id;
  });
  after(async () => {
    await app.close();
    await lite.close();
  });

  it('locks every table with row security (Supabase web API safety)', async () => {
    const r = await lite.query("SELECT relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relkind = 'r' AND NOT c.relrowsecurity");
    assert.deepEqual(r.rows, []);
  });

  it('rejects unauthenticated and wrong-role calls', async () => {
    assert.equal((await call('GET', '/bookings')).status, 401);
    assert.equal((await call('GET', '/admin/stats', undefined, cust)).status, 403);
    assert.equal((await call('POST', '/bookings', {}, driver)).status, 403);
  });

  it('registers, blocks duplicates, bad passwords and wrong passwords', async () => {
    assert.equal((await call('POST', '/auth/register', { email: 'C@x.ph', name: 'Dup', password: 'password1' })).status, 409);
    assert.equal((await call('POST', '/auth/register', { email: 'z@x.ph', name: 'Z', password: 'short' })).status, 400);
    assert.equal((await call('POST', '/auth/login', { email: 'c@x.ph', password: 'nope' })).status, 401);
    assert.equal((await call('POST', '/auth/login', { email: 'c@x.ph', password: 'password1', app: 'driver' })).status, 401);
    assert.equal((await call('GET', '/me', undefined, cust)).json.role, 'customer');
  });

  it('gives a server-side fare estimate and ignores a tiny claimed distance', async () => {
    const e = (await call('POST', '/fare/estimate', { service: 'sakay', km: 0, pickup, drop })).json;
    assert.ok(e.km > 2, 'km is at least the straight line');
    assert.equal(e.fare, fareFor('sakay', e.km));
  });

  it('creates a booking with the server fare, not a client fare', async () => {
    const r = await call('POST', '/bookings', { service: 'pabili', km: 3, pickup, drop, fare: 1, note: 'Bread', paymentMethod: 'gcash', customerMobile: '09171234567' }, cust);
    assert.equal(r.status, 201);
    assert.notEqual(r.json.fare, 1);
    assert.equal(r.json.fare, fareFor('pabili', r.json.km));
    assert.equal(r.json.customer_name, 'Cust');
    assert.equal(r.json.customer_mobile, '09171234567');
    bookingId = r.json.id;
    assert.equal((await call('POST', '/bookings', { service: 'bad', km: 3, pickup, drop }, cust)).status, 400);
  });

  it('keeps bookings private to their owner', async () => {
    assert.equal((await call('GET', `/bookings/${bookingId}`, undefined, other)).status, 404);
    assert.equal((await call('GET', `/bookings/${bookingId}`, undefined, cust)).status, 200);
    assert.equal((await call('GET', '/bookings', undefined, other)).json.length, 0);
  });

  it('keeps unapproved or offline drivers away from jobs', async () => {
    assert.equal((await call('PUT', '/driver/online', { online: true }, driver)).status, 403);
    assert.equal((await call('POST', `/bookings/${bookingId}/accept`, undefined, driver)).status, 403);
    assert.equal((await call('POST', `/admin/drivers/${driverId}/approve`, undefined, admin)).status, 201);
    assert.deepEqual((await call('GET', '/bookings/open', undefined, driver)).json, []);
    assert.equal((await call('POST', `/bookings/${bookingId}/accept`, undefined, driver)).status, 400);
    assert.equal((await call('PUT', '/driver/online', { online: true }, driver)).status, 200);
  });

  it('shows open jobs, and only one driver can take a job', async () => {
    assert.equal((await call('PUT', '/driver/location', { lat: 10.14, lng: 124.84 }, driver)).status, 200);
    const open = (await call('GET', '/bookings/open', undefined, driver)).json;
    assert.equal(open.length, 1);
    assert.ok(open[0].away_km > 0);
    assert.equal(open[0].customer_mobile, null, 'number is hidden until accepted');
    assert.equal(open[0].customer_name, 'Cust');
    const d2 = (await call('POST', '/auth/register-driver', { email: 'd2@x.ph', name: 'D2', password: 'password1', phone: '0918' })).json;
    await call('POST', `/admin/drivers/${d2.user.id}/approve`, undefined, admin);
    await call('PUT', '/driver/online', { online: true }, d2.token);
    const [a, b] = await Promise.all([
      call('POST', `/bookings/${bookingId}/accept`, undefined, driver),
      call('POST', `/bookings/${bookingId}/accept`, undefined, d2.token),
    ]);
    assert.deepEqual([a.status, b.status].sort(), [201, 400]);
    if (b.status === 201) {
      // d2 won; hand the trip to the main driver for the rest of the test.
      await call('POST', `/bookings/${bookingId}/cancel`, undefined, d2.token);
      assert.equal((await call('POST', `/bookings/${bookingId}/accept`, undefined, driver)).status, 201);
    }
  });

  it('shows the driver to the customer only, with an arrival estimate', async () => {
    const r = await call('GET', `/bookings/${bookingId}/driver-location`, undefined, cust);
    assert.equal(r.status, 200);
    assert.ok(r.json.etaMinutes >= 1);
    assert.equal((await call('GET', `/bookings/${bookingId}/driver-location`, undefined, other)).status, 404);
  });

  it('follows the trip steps in order', async () => {
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'nonsense' }, driver)).status, 400);
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'arrived' }, driver)).status, 201);
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'ongoing' }, driver)).status, 201);
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'completed' }, driver)).status, 201);
    assert.equal((await call('POST', `/bookings/${bookingId}/cancel`, undefined, cust)).status, 400);
  });

  it('lets a customer rate once, and totals the driver summary', async () => {
    assert.equal((await call('POST', `/bookings/${bookingId}/rate`, { rating: 9 }, cust)).status, 400);
    assert.equal((await call('POST', `/bookings/${bookingId}/rate`, { rating: 5, comment: 'Great' }, cust)).status, 201);
    assert.equal((await call('POST', `/bookings/${bookingId}/rate`, { rating: 1 }, cust)).status, 400);
    assert.equal((await call('POST', `/bookings/${bookingId}/rate`, { rating: 5 }, other)).status, 400);
    const me = (await call('GET', '/driver/me', undefined, driver)).json;
    assert.equal(me.trips, 1);
    assert.equal(me.rating, 5);
  });

  const sign = (body: string, secret = WH, ts = Math.floor(Date.now() / 1000)) =>
    `t=${ts},te=${crypto.createHmac('sha256', secret).update(`${ts}.${body}`).digest('hex')},li=`;
  const paidEvent = (id: string, centavos: number, session = 'cs_test_1') =>
    JSON.stringify({ data: { attributes: { type: 'checkout_session.payment.paid', data: { id: session, attributes: { reference_number: id, payments: [{ attributes: { status: 'paid', amount: centavos } }] } } } } });

  it('marks a booking paid only for a correctly signed webhook with the right amount', async () => {
    const b = (await call('POST', '/bookings', { service: 'sakay', km: 5, pickup, drop, paymentMethod: 'gcash' }, cust)).json;
    const body = paidEvent(b.id, b.fare * 100);
    assert.equal((await call('POST', '/webhooks/paymongo', body, undefined, { 'paymongo-signature': sign(body, 'wrong') })).status, 401);
    assert.equal((await call('POST', '/webhooks/paymongo', body)).status, 401);
    assert.equal((await call('GET', `/bookings/${b.id}`, undefined, cust)).json.payment_status, 'unpaid');
    assert.equal((await call('POST', '/webhooks/paymongo', body, undefined, { 'paymongo-signature': sign(body) })).status, 201);
    assert.equal((await call('GET', `/bookings/${b.id}`, undefined, cust)).json.payment_status, 'paid');
    // A repeated webhook changes nothing.
    assert.equal((await call('POST', '/webhooks/paymongo', body, undefined, { 'paymongo-signature': sign(body) })).status, 201);
    const rows = await lite.query("SELECT count(*)::int AS n FROM payments WHERE booking_id = $1", [b.id]);
    assert.equal((rows.rows[0] as any).n, 1);
  });

  it('flags a wrong amount for review and lists paid cancellations for refund', async () => {
    const b = (await call('POST', '/bookings', { service: 'sakay', km: 5, pickup, drop, paymentMethod: 'gcash' }, cust)).json;
    const bad = paidEvent(b.id, 100, 'cs_test_2');
    await call('POST', '/webhooks/paymongo', bad, undefined, { 'paymongo-signature': sign(bad) });
    assert.equal((await call('GET', `/bookings/${b.id}`, undefined, cust)).json.payment_status, 'review');
    const good = paidEvent(b.id, b.fare * 100, 'cs_test_3');
    await call('POST', '/webhooks/paymongo', good, undefined, { 'paymongo-signature': sign(good) });
    await call('POST', `/bookings/${b.id}/cancel`, undefined, cust);
    const due = (await call('GET', '/admin/bookings?flag=refund', undefined, admin)).json;
    assert.ok(due.some((x: any) => x.id === b.id));
    assert.equal(due.find((x: any) => x.id === b.id).customer_name, 'Cust');
    assert.equal((await call('POST', `/admin/bookings/${b.id}/refunded`, undefined, admin)).status, 201);
    const stats = (await call('GET', '/admin/stats', undefined, admin)).json;
    assert.equal(stats.drivers, 2);
    assert.equal(stats.refunds_due, 0);
  });

  it('refuses checkout when no online payment is set up', async () => {
    assert.equal((await call('POST', '/payments/checkout', { bookingId: bookingId, method: 'gcash' }, cust)).status, 400);
    assert.equal((await call('POST', '/payments/demo-confirm', { bookingId, key: 'x' })).status, 404);
  });

  it('demo payment page marks a booking paid only with the right link key', async () => {
    config.demoPayments = true;
    try {
      const b = (await call('POST', '/bookings', { service: 'sakay', km: 5, pickup, drop, paymentMethod: 'maya' }, cust)).json;
      assert.equal((await call('POST', '/payments/checkout', { bookingId: b.id, method: 'maya' }, other)).status, 404);
      const r = await call('POST', '/payments/checkout', { bookingId: b.id, method: 'maya' }, cust);
      assert.equal(r.status, 201);
      const url = new URL(r.json.url);
      assert.equal(url.pathname, '/demo-pay.html');
      const key = url.searchParams.get('k')!;
      assert.equal((await call('POST', '/payments/demo-confirm', { bookingId: b.id, key: 'wrong' })).status, 403);
      assert.equal((await call('GET', `/bookings/${b.id}`, undefined, cust)).json.payment_status, 'unpaid');
      assert.equal((await call('POST', '/payments/demo-confirm', { bookingId: b.id, key })).status, 201);
      assert.equal((await call('GET', `/bookings/${b.id}`, undefined, cust)).json.payment_status, 'paid');
      assert.equal((await call('POST', '/payments/demo-confirm', { bookingId: b.id, key })).json.already, true);
      // The key for one booking does not work for another.
      const c2 = (await call('POST', '/bookings', { service: 'sakay', km: 5, pickup, drop, paymentMethod: 'maya' }, cust)).json;
      assert.equal((await call('POST', '/payments/demo-confirm', { bookingId: c2.id, key })).status, 403);
      const page = await fetch(base + '/demo-pay.html');
      assert.equal(page.status, 200);
      assert.match(await page.text(), /no real money/);
    } finally {
      config.demoPayments = false;
    }
    assert.equal((await call('POST', '/payments/checkout', { bookingId, method: 'gcash' }, cust)).status, 400);
  });
});
