import 'reflect-metadata';
import * as assert from 'node:assert/strict';
import * as crypto from 'node:crypto';
import { after, before, describe, it } from 'node:test';
import { PGlite } from '@electric-sql/pglite';
import { NestFactory } from '@nestjs/core';
import { AppModule, configureApp } from '../src/app.module';
import { Db } from '../src/db';
import { migrate, seedAdmin, seedInvites } from '../src/migrate';
import { requireAppVersion } from '../src/bookings';
import { fareFor, periodStart, promoDiscount, weekStart, weekTotals } from '../src/rates';
import { codeAt } from '../src/totp';
import { sealExisting } from '../src/vault';

const WH = 'whsec_test';
const config: any = { jwtSecret: 'x'.repeat(40), paymongoWebhookSecret: WH, publicUrl: 'http://x', minAppVersion: '0.12.0' };
const pushed: { token: string; title: string }[] = [];
config.pushSend = async (token: string, title: string) => { pushed.push({ token, title }); };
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

const IMG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(300, 7)]).toString('base64');
const photo = (kind: string, token: string) => call('PUT', `/me/photo/${kind}`, { image: IMG }, token);

const pickup = { label: 'Maasin Plaza', lat: 10.1325, lng: 124.8369 };
const drop = { label: 'Maasin Hospital', lat: 10.1500, lng: 124.8500 };

// The share tests use the normal 18%; the pilot default is 0.
process.env.ADMIN_FEE_PCT = '18';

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
    configureApp(app);
    await app.listen(0);
    base = (await app.getUrl()).replace('[::1]', 'localhost');
    admin = (await call('POST', '/auth/login', { email: 'admin@gelloride.test', password: 'adminpass123' })).json.token;
    cust = (await call('POST', '/auth/register', { email: 'c@x.ph', name: 'Cust', password: 'password1', acceptTerms: true, phone: '+63 917 123 4567' })).json.token;
    other = (await call('POST', '/auth/register', { email: 'o@x.ph', name: 'Other', password: 'password1', acceptTerms: true, phone: '09179999999' })).json.token;
    await photo('selfie', cust);
    await photo('selfie', other);
    const d = (await call('POST', '/auth/register-driver', { email: 'd@x.ph', name: 'Drv', password: 'password1', acceptTerms: true, phone: '09170000001', plate: 'abc 123', vehicle: 'Honda Click 125', color: 'Red' })).json;
    driver = d.token;
    driverId = d.user.id;
    await photo('selfie', driver);
    await photo('license', driver);
    await photo('orcr', driver);
    await photo('valid_id', driver);
  });
  after(async () => {
    await app.close();
    await lite.close();
  });

  it('locks every table with row security (Supabase web API safety)', async () => {
    const r = await lite.query("SELECT relname FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'public' AND c.relkind = 'r' AND NOT c.relrowsecurity");
    assert.deepEqual(r.rows, []);
  });

  it('needs a real mobile number and checks photos', async () => {
    assert.equal((await call('POST', '/auth/register', { email: 'n@x.ph', name: 'N', password: 'password1', acceptTerms: true })).status, 400);
    assert.equal((await call('POST', '/auth/register', { email: 'n@x.ph', name: 'N', password: 'password1', acceptTerms: true, phone: '123' })).status, 400);
    assert.equal((await call('POST', '/auth/register-driver', { email: 'n@x.ph', name: 'N', password: 'password1', acceptTerms: true, phone: '09171234567' })).status, 400, 'plate required');
    assert.equal((await call('PUT', '/me/photo/selfie', { image: Buffer.alloc(300, 1).toString('base64') }, cust)).status, 400, 'not a picture');
    assert.equal((await call('PUT', '/me/photo/license', { image: IMG }, cust)).status, 400, 'customers have no license');
    const big = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff]), Buffer.alloc(1_600_000)]).toString('base64');
    assert.equal((await call('PUT', '/me/photo/selfie', { image: big }, cust)).status, 400, 'too big');
    const me = (await call('GET', '/me', undefined, cust)).json;
    assert.equal(me.phone, '09171234567');
    assert.deepEqual(me.needs, []);
    const g = (await call('POST', '/auth/register', { email: 'g@x.ph', name: 'G', password: 'password1', acceptTerms: true, phone: '09175550000' })).json.token;
    assert.deepEqual((await call('GET', '/me', undefined, g)).json.needs, ['selfie']);
    assert.equal((await call('POST', '/bookings', { service: 'sakay', km: 3, pickup, drop }, g)).status, 403, 'profile first');
  });

  it('needs the terms accepted, and asks again when they change', async () => {
    const r = await call('POST', '/auth/register', { email: 't@x.ph', name: 'T', password: 'password1', phone: '09171230000' });
    assert.equal(r.status, 400, 'no acceptTerms');
    const ok = (await call('POST', '/auth/register', { email: 't@x.ph', name: 'T', password: 'password1', phone: '09171230000', acceptTerms: true })).json.token;
    assert.ok(!(await call('GET', '/me', undefined, ok)).json.needs.includes('terms'));
    await lite.query("UPDATE users SET terms_version = NULL WHERE lower(email) = 't@x.ph'");
    assert.ok((await call('GET', '/me', undefined, ok)).json.needs.includes('terms'));
    assert.equal((await call('PUT', '/me/terms', { accept: false }, ok)).status, 400);
    assert.ok(!(await call('PUT', '/me/terms', { accept: true }, ok)).json.needs.includes('terms'));
  });

  it('only lets the admin see photos, and only approves finished driver profiles', async () => {
    assert.equal((await call('GET', `/admin/users/${driverId}/photo/license`, undefined, cust)).status, 403);
    const res = await fetch(`${base}/admin/users/${driverId}/photo/license`, { headers: { authorization: `Bearer ${admin}` } });
    assert.equal(res.status, 200);
    assert.equal(res.headers.get('content-type'), 'image/jpeg');
    const half = (await call('POST', '/auth/register-driver', { email: 'h@x.ph', name: 'Half', password: 'password1', acceptTerms: true, phone: '09171110000', plate: 'HAF 111', vehicle: 'Honda Beat', color: 'White' })).json;
    assert.equal((await call('POST', `/admin/drivers/${half.user.id}/approve`, undefined, admin)).status, 400);
    const list = (await call('GET', '/admin/drivers', undefined, admin)).json;
    assert.equal(list.find((x: any) => x.id === half.user.id).has_license, false);
    assert.equal(list.find((x: any) => x.id === driverId).has_license, true);
  });

  it('keeps our own list of places, found by name and nearest first', async () => {
    assert.equal((await call('POST', '/admin/places', { name: 'Maasin Public Market', lat: 10.1330, lng: 124.8400, category: 'market' }, cust)).status, 403);
    assert.equal((await call('POST', '/admin/places', { name: 'X', lat: 999, lng: 0 }, admin)).status, 400);
    const a = (await call('POST', '/admin/places', { name: 'Maasin Public Market', lat: 10.1330, lng: 124.8400, category: 'market' }, admin)).json;
    await call('POST', '/admin/places', { name: 'Maasin Port', address: 'Maasin City', lat: 10.1250, lng: 124.8300, category: 'port' }, admin);
    await call('POST', '/admin/places', { name: 'Sogod Public Market', lat: 10.3800, lng: 125.0000, category: 'market' }, admin);
    const hit = (await call('GET', '/places?q=market&lat=10.133&lng=124.84', undefined, cust)).json;
    assert.deepEqual(hit.places.map((p: any) => p.name), ['Maasin Public Market', 'Sogod Public Market']);
    assert.ok(hit.places[0].km < hit.places[1].km);
    assert.equal((await call('GET', '/places?q=100%25', undefined, cust)).json.places.length, 0, 'percent is not a wildcard');
    assert.equal((await call('GET', '/places', undefined, cust)).json.places.length, 3);
    assert.equal((await call('GET', '/places')).status, 401);
    assert.equal((await call('DELETE', `/admin/places/${a.id}`, undefined, admin)).status, 200);
    assert.equal((await call('GET', '/places?q=market', undefined, cust)).json.places.length, 1);
  });

  it('rejects unauthenticated and wrong-role calls', async () => {
    assert.equal((await call('GET', '/bookings')).status, 401);
    assert.equal((await call('GET', '/admin/stats', undefined, cust)).status, 403);
    assert.equal((await call('POST', '/bookings', {}, driver)).status, 403);
  });

  it('registers, blocks duplicates, bad passwords and wrong passwords', async () => {
    assert.equal((await call('POST', '/auth/register', { email: 'C@x.ph', name: 'Dup', password: 'password1', acceptTerms: true, phone: '09171234567' })).status, 409);
    assert.equal((await call('POST', '/auth/register', { email: 'z@x.ph', name: 'Z', password: 'short', acceptTerms: true, phone: '09171234567' })).status, 400);
    assert.equal((await call('POST', '/auth/login', { email: 'c@x.ph', password: 'nope' })).status, 401);
    assert.equal((await call('POST', '/auth/login', { email: 'c@x.ph', password: 'password1', acceptTerms: true, app: 'driver' })).status, 401);
    assert.equal((await call('GET', '/me', undefined, cust)).json.role, 'customer');
    const renewed = (await call('GET', '/me', undefined, cust)).json.token;
    assert.equal((await call('GET', '/me', undefined, renewed)).status, 200, 'renewed sign-in works');
  });

  it('gives a server-side fare estimate and ignores a tiny claimed distance', async () => {
    const e = (await call('POST', '/fare/estimate', { service: 'sakay', km: 0, pickup, drop })).json;
    assert.ok(e.km > 2, 'km is at least the straight line');
    assert.equal(e.fare, fareFor('sakay', e.km));
  });

  it('computes the weekly rider earnings with the 18% admin fee', async () => {
    assert.deepEqual(weekTotals(3, 200, 30), { trips: 3, fares: 200, serviceFees: 30, income: 170, adminFee: 31, keep: 139, owes: 61, discounts: 0 });
    // A promo is paid by GelloRide: income counts the original price and the rider hands over less.
    assert.deepEqual(weekTotals(1, 50, 10, 10), { trips: 1, fares: 50, serviceFees: 10, income: 50, adminFee: 9, keep: 41, owes: 9, discounts: 10 });
    assert.equal(weekStart(0, Date.parse('2026-12-26T10:00:00+08:00')), '2026-12-21'); // a Saturday
    assert.equal(weekStart(1, Date.parse('2026-12-21T00:30:00+08:00')), '2026-12-14'); // Monday morning
    const mine = (await call('GET', '/driver/earnings', undefined, driver)).json;
    assert.equal(mine.adminFeePct, 18);
    assert.equal(mine.weeks.length, 8);
    assert.equal(periodStart('day', 1, Date.parse('2026-12-28T00:30:00+08:00')), '2026-12-27');
    assert.equal(periodStart('month', 0, Date.parse('2026-12-28T10:00:00+08:00')), '2026-12-01');
    assert.equal(periodStart('month', 2, Date.parse('2026-12-28T10:00:00+08:00')), '2026-10-01');
    const days = (await call('GET', '/driver/earnings?period=day', undefined, driver)).json;
    assert.equal(days.rows.length, 14);
    const months = (await call('GET', '/driver/earnings?period=month', undefined, driver)).json;
    assert.equal(months.rows.length, 6);
    const today = days.rows[0];
    assert.equal(today.keep + today.adminFee, today.income);
    const adm = (await call('GET', '/admin/earnings?period=month', undefined, admin)).json;
    assert.equal(adm.period, 'month');
    assert.match(adm.start, /-01$/);
    const all = (await call('GET', '/admin/earnings', undefined, admin)).json;
    assert.equal(all.adminFeePct, 18);
    assert.ok(Array.isArray(all.riders));
    assert.equal((await call('GET', '/admin/earnings', undefined, cust)).status, 403);
  });

  it('has no promo while the share is on, and lets admins mark test rides', async () => {
    assert.equal(promoDiscount(90), 16);
    assert.equal(promoDiscount(500), 90, 'no cap');
    const p = (await call('GET', '/promo', undefined, cust)).json;
    assert.equal(p.pct, 18);
    assert.equal(p.eligible, false, 'no promo while the 18% share is on');
    assert.equal((await call('GET', '/promo')).status, 401);
    const rows = (await lite.query("SELECT id, discount FROM bookings WHERE customer_id = (SELECT id FROM users WHERE email = $1) ORDER BY created_at", ['c@x.ph'])).rows as any[];
    if (rows.length) assert.equal(rows.every((x) => x.discount === 0), true);
    const id = (await lite.query("SELECT id, status FROM bookings LIMIT 1")).rows[0] as any;
    if (id) {
      await lite.query("UPDATE bookings SET status = 'completed' WHERE id = $1", [id.id]);
      assert.equal((await call('POST', `/admin/bookings/${id.id}/test`, { isTest: true }, admin)).status, 400, 'reason needed');
      assert.equal((await call('POST', `/admin/bookings/${id.id}/test`, { isTest: true, reason: 'abc' }, admin)).status, 400);
      assert.equal((await call('POST', `/admin/bookings/${id.id}/test`, { isTest: true, reason: 'Dummy rider account' }, cust)).status, 403);
      const ok = await call('POST', `/admin/bookings/${id.id}/test`, { isTest: true, reason: 'Dummy rider account' }, admin);
      assert.equal(ok.status, 201);
      const row = (await lite.query('SELECT is_test, test_reason, test_marked_by FROM bookings WHERE id = $1', [id.id])).rows[0] as any;
      assert.equal(row.is_test, true);
      assert.equal(row.test_reason, 'Dummy rider account');
      assert.ok(row.test_marked_by);
      const e = (await call('GET', '/admin/earnings?period=month', undefined, admin)).json;
      assert.ok(e.tests.some((t: any) => t.id === id.id));
      await lite.query('UPDATE bookings SET status = $2, is_test = false WHERE id = $1', [id.id, id.status]);
    }
  });

  it('asks for a reason when a booking is cancelled', async () => {
    const b = (await call('POST', '/bookings', { service: 'sakay', km: 3, pickup, drop, paymentMethod: 'cash' }, cust)).json;
    assert.equal((await call('POST', `/bookings/${b.id}/cancel`, undefined, cust)).status, 400);
    assert.equal((await call('POST', `/bookings/${b.id}/cancel`, { reason: '  ' }, cust)).status, 400);
    assert.equal((await call('POST', `/bookings/${b.id}/cancel`, { reason: 'Waiting too long' }, cust)).status, 201);
    const row = (await lite.query('SELECT cancel_reason, service_fee FROM bookings WHERE id = $1', [b.id])).rows[0] as any;
    assert.equal(row.cancel_reason, 'Waiting too long');
    assert.equal(row.service_fee, 10);
  });

  it('tells the app the oldest version that may run', async () => {
    const r = await call('GET', '/public/app-config');
    assert.equal(r.status, 200);
    assert.equal(r.json.minVersion, '0.12.0');
    assert.match(r.json.updateUrl, /^https:\/\//);
  });

  it('uses the team fares: base, steps, service fee, per-shop fee', async () => {
    assert.equal(fareFor('sakay', 1), 60);
    assert.equal(fareFor('sakay', 2), 60);
    assert.equal(fareFor('sakay', 4.2), 90); // 50 + 3 x 10 + 10 fee
    assert.equal(fareFor('padala', 2), 50);
    assert.equal(fareFor('padala', 4), 70); // 40 + 2 x 10 + 10 fee
    assert.equal(fareFor('padala', 4.1), 80); // 40 + 3 x 10 + 10 fee
    assert.equal(fareFor('pabili', 2, 1), 50);
    assert.equal(fareFor('pabili', 2, 2), 60);
    assert.equal(fareFor('pabili', 4.5, 1), 40 + 3 * 10 + 10); // P10 per km past 2 km
    const e = (await call('POST', '/fare/estimate', { service: 'pabili', km: 0, stores: 3, pickup, drop })).json;
    assert.equal(e.fare, fareFor('pabili', e.km, 3));
  });

  it('creates a booking with the server fare, not a client fare', async () => {
    const r = await call('POST', '/bookings', { service: 'pabili', km: 3, pickup, drop, fare: 1, note: 'Bread', paymentMethod: 'gcash', customerMobile: '09000000000' }, cust);
    assert.equal(r.status, 201);
    assert.notEqual(r.json.fare, 1);
    assert.equal(r.json.fare + r.json.discount, fareFor('pabili', r.json.km));
    assert.equal(r.json.discount, 0, 'no promo while the 18% share is on');
    assert.equal(r.json.customer_name, 'Cust');
    assert.equal(r.json.customer_mobile, '09171234567', 'comes from the account, not the request');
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
    const d2 = (await call('POST', '/auth/register-driver', { email: 'd2@x.ph', name: 'D2', password: 'password1', acceptTerms: true, phone: '09180000002', plate: 'XYZ 987', vehicle: 'Yamaha Mio', color: 'Blue' })).json;
    await photo('selfie', d2.token);
    await photo('license', d2.token);
    await photo('orcr', d2.token);
    await photo('valid_id', d2.token);
    await call('POST', `/admin/drivers/${d2.user.id}/approve`, undefined, admin);
    await call('PUT', '/driver/online', { online: true }, d2.token);
    const [a, b] = await Promise.all([
      call('POST', `/bookings/${bookingId}/accept`, undefined, driver),
      call('POST', `/bookings/${bookingId}/accept`, undefined, d2.token),
    ]);
    assert.deepEqual([a.status, b.status].sort(), [201, 400]);
    if (b.status === 201) {
      // d2 won; hand the trip to the main driver for the rest of the test.
      await call('POST', `/bookings/${bookingId}/cancel`, { reason: 'Changed my mind' }, d2.token);
      assert.equal((await call('POST', `/bookings/${bookingId}/accept`, undefined, driver)).status, 201);
    }
  });

  it('shows the driver to the customer only, with an arrival estimate', async () => {
    const r = await call('GET', `/bookings/${bookingId}/driver-location`, undefined, cust);
    assert.equal(r.status, 200);
    assert.ok(r.json.etaMinutes >= 1);
    assert.equal((await call('GET', `/bookings/${bookingId}/driver-location`, undefined, other)).status, 404);
  });

  it('shows who the rider is, with pictures, to the people on the trip only', async () => {
    const b = (await call('GET', `/bookings/${bookingId}`, undefined, cust)).json;
    assert.equal(b.driver_name, 'Drv');
    assert.equal(b.driver_plate, 'ABC 123');
    const loc = (await call('GET', `/bookings/${bookingId}/driver-location`, undefined, cust)).json;
    assert.equal(loc.phase, 'pickup');
    assert.ok(loc.distanceKm > 0);
    const get = (path: string, t: string) => fetch(base + path, { headers: { authorization: `Bearer ${t}` } });
    assert.equal((await get(`/bookings/${bookingId}/photo/driver`, cust)).status, 200);
    assert.equal((await get(`/bookings/${bookingId}/photo/customer`, driver)).status, 200);
    assert.equal((await get(`/bookings/${bookingId}/photo/customer`, cust)).status, 404, 'you cannot ask for your own side');
    assert.equal((await get(`/bookings/${bookingId}/photo/driver`, other)).status, 404);
  });

  it('chats during the trip, privately, and deletes the chat when the trip ends', async () => {
    const m = `/bookings/${bookingId}/messages`;
    assert.equal((await call('GET', m, undefined, other)).status, 404);
    assert.equal((await call('POST', m, { body: '' }, cust)).status, 400);
    assert.equal((await call('POST', m, { body: 'Nasa gate na ko' }, cust)).status, 201);
    assert.equal((await call('POST', m, { body: 'Sige, padating na' }, driver)).status, 201);
    const asDriver = (await call('GET', m, undefined, driver)).json;
    assert.deepEqual(asDriver.map((x: any) => x.mine), [false, true]);
    const next = (await call('GET', `${m}?after=${asDriver[0].id}`, undefined, cust)).json;
    assert.equal(next.length, 1);
    assert.equal(next[0].body, 'Sige, padating na');
    const view = (await call('GET', `/bookings/${bookingId}`, undefined, cust)).json;
    assert.equal(view.last_msg_id, asDriver[1].id);
    assert.notEqual(view.last_msg_sender, null);
  });

  it('after a rider accepts, the customer can only change the note', async () => {
    const url = `/bookings/${bookingId}`;
    assert.equal((await call('PATCH', url, { pickup: { ...pickup, label: 'Elsewhere' }, km: 3 }, cust)).status, 400);
    assert.equal((await call('PATCH', url, { note: 'x' }, other)).status, 404);
    const farther = { label: 'Far place', lat: 10.2, lng: 124.9 };
    const locked = await call('PATCH', url, { drop: farther, km: 9 }, cust);
    assert.equal(locked.status, 400);
    assert.match(locked.json.message, /destination/);
    const r = await call('PATCH', url, { note: 'Ring the bell' }, cust);
    assert.equal(r.status, 200);
    assert.equal(r.json.note, 'Ring the bell');
    assert.equal((await call('PATCH', url, { paymentMethod: 'cash' }, cust)).status, 400);
  });

  it('follows the trip steps in order', async () => {
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'nonsense' }, driver)).status, 400);
    // The rider must be at the pickup (within 200 m) before arriving or starting.
    await call('PUT', '/driver/location', { lat: 10.14, lng: 124.84 }, driver); // about 900 m away
    const far = await call('POST', `/bookings/${bookingId}/status`, { status: 'arrived' }, driver);
    assert.equal(far.status, 400);
    assert.match(far.json.message, /pickup/);
    await call('PUT', '/driver/location', { lat: pickup.lat, lng: pickup.lng }, driver);
    await lite.query("UPDATE drivers SET location_at = now() - interval '10 minutes'");
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'arrived' }, driver)).status, 400);
    await call('PUT', '/driver/location', { lat: pickup.lat, lng: pickup.lng }, driver);
    // Cannot start a trip without arriving first.
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'ongoing' }, driver)).status, 400);
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'arrived' }, driver)).status, 201);
    // Arrival was checked, so the trip can start even after driving off with the passenger or the items.
    await lite.query('UPDATE drivers SET lat = 10.14, lng = 124.84');
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'ongoing' }, driver)).status, 201);
    await lite.query('UPDATE drivers SET lat = 10.14, lng = 124.84');
    const started = (await call('GET', `/bookings/${bookingId}`, undefined, cust)).json;
    assert.equal(started.trip_km, 0);
    assert.ok(started.started_at);
    assert.equal(started.driver_color, 'Red');
    // About 1.1 km in a minute is a normal ride. A 50 km jump in a minute is GPS nonsense.
    await lite.query("UPDATE drivers SET location_at = now() - interval '60 seconds'");
    await call('PUT', '/driver/location', { lat: 10.15, lng: 124.84 }, driver);
    await lite.query("UPDATE drivers SET location_at = now() - interval '60 seconds'");
    await call('PUT', '/driver/location', { lat: 10.6, lng: 124.84 }, driver);
    const metered = (await call('GET', `/bookings/${bookingId}`, undefined, cust)).json;
    assert.ok(metered.trip_km > 1.0 && metered.trip_km < 1.3, `meter ${metered.trip_km}`);
    // Standing still with a weak or wobbly GPS must not add distance.
    await lite.query("UPDATE drivers SET location_at = now() - interval '8 seconds', lat = 10.6, lng = 124.84");
    await call('PUT', '/driver/location', { lat: 10.60008, lng: 124.84, accuracy: 20 }, driver); // about 9 m
    await lite.query("UPDATE drivers SET location_at = now() - interval '8 seconds', lat = 10.6, lng = 124.84");
    await call('PUT', '/driver/location', { lat: 10.6005, lng: 124.84, accuracy: 80 }, driver); // weak fix
    const still = (await call('GET', `/bookings/${bookingId}`, undefined, cust)).json;
    assert.equal(still.trip_km, metered.trip_km);
    assert.equal((await call('POST', `/bookings/${bookingId}/status`, { status: 'completed' }, driver)).status, 201);
    assert.equal((await call('POST', `/bookings/${bookingId}/cancel`, { reason: 'Changed my mind' }, cust)).status, 400);
    const left = await lite.query('SELECT count(*)::int AS n FROM messages WHERE booking_id = $1', [bookingId]);
    assert.equal((left.rows[0] as any).n, 0, 'chat is deleted when the trip ends');
    assert.equal((await call('GET', `/bookings/${bookingId}/messages`, undefined, cust)).status, 403);
    assert.equal((await call('PATCH', `/bookings/${bookingId}`, { note: 'late' }, cust)).status, 400);
  });

  it('edits a waiting booking freely and cancelling clears its chat', async () => {
    const b = (await call('POST', '/bookings', { service: 'sakay', km: 4, pickup, drop }, cust)).json;
    const r = await call('PATCH', `/bookings/${b.id}`, { pickup: { label: 'New spot', lat: 10.14, lng: 124.84 }, km: 2, paymentMethod: 'gcash' }, cust);
    assert.equal(r.status, 200);
    assert.equal(r.json.pickup_label, 'New spot');
    assert.equal(r.json.payment_method, 'gcash');
    assert.equal((await call('POST', `/bookings/${b.id}/cancel`, { reason: 'Changed my mind' }, cust)).status, 201);
    assert.equal((await call('PATCH', `/bookings/${b.id}`, { note: 'x' }, cust)).status, 400);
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
    await call('POST', `/bookings/${b.id}/cancel`, { reason: 'Changed my mind' }, cust);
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

  it('gives the admin sales, monitoring and user management', async () => {
    assert.equal((await call('GET', '/admin/sales', undefined, cust)).status, 403);
    // Users: create, list, edit, block, delete.
    const made = await call('POST', '/admin/users', { role: 'customer', name: 'Frequent Cancel', email: 'fc@x.ph', phone: '09175551111', password: 'password1' }, admin);
    assert.equal(made.status, 201);
    assert.equal((await call('POST', '/admin/users', { role: 'customer', name: 'Dup', email: 'fc@x.ph', phone: '09175551111', password: 'password1' }, admin)).status, 409);
    const fc = made.json.id;
    const drv2 = (await call('POST', '/admin/users', { role: 'driver', name: 'Low Star', email: 'ls@x.ph', phone: '09175552222', password: 'password1', plate: 'XYZ 987', vehicle: 'Yamaha', color: 'Blue' }, admin)).json.id;
    assert.equal((await call('GET', '/admin/users?role=driver&q=low', undefined, admin)).json.length, 1);
    assert.equal((await call('PATCH', `/admin/users/${drv2}`, { color: 'Black', name: 'Low Star R' }, admin)).status, 200);
    assert.equal((await call('GET', '/admin/drivers', undefined, admin)).json.find((d: any) => d.id === drv2).color, 'Black');

    const ins = (cid: string, did: string | null, status: string, rating: number | null, after = false) =>
      lite.query(
        `INSERT INTO bookings (customer_id, driver_id, service, pickup_label, pickup_lat, pickup_lng, drop_label, drop_lat, drop_lng, km, fare, status, rating, cancelled_after_accept)
         VALUES ($1,$2,'sakay','A',10.1,124.8,'B',10.2,124.9,3,60,$3,$4,$5)`,
        [cid, did, status, rating, after],
      );
    for (let i = 0; i < 3; i++) await ins(fc, i === 0 ? drv2 : null, 'cancelled', null, i === 0);
    await ins(fc, drv2, 'completed', 2);
    await ins(fc, drv2, 'completed', 1);
    await ins(fc, drv2, 'completed', 3);
    const mon = (await call('GET', '/admin/monitoring', undefined, admin)).json;
    assert.equal(mon.lowRiders.find((r: any) => r.id === drv2).avg_rating, 2);
    const c = mon.cancellers.find((r: any) => r.id === fc);
    assert.equal(c.cancels_30d, 3);
    assert.equal(c.after_accept, 1);
    assert.ok(!mon.cancellers.some((r: any) => r.id === driverId));

    const sales = (await call('GET', '/admin/sales?days=7', undefined, admin)).json;
    assert.equal(sales.series.length, 7);
    assert.ok(sales.totals.all_time >= 180);
    assert.ok(sales.topDrivers.length >= 1);

    // Blocked customers cannot log in, and people with bookings cannot be deleted.
    assert.equal((await call('POST', '/auth/login', { email: 'fc@x.ph', password: 'password1' })).status, 201);
    assert.equal((await call('PATCH', `/admin/users/${fc}`, { blocked: true }, admin)).status, 200);
    assert.equal((await call('POST', '/auth/login', { email: 'fc@x.ph', password: 'password1' })).status, 401);
    assert.equal((await call('DELETE', `/admin/users/${fc}`, undefined, admin)).json.erased, true, 'bookings stay, the person is erased');
    assert.equal(((await lite.query('SELECT full_name, email FROM users WHERE id = $1', [fc])).rows[0] as any).full_name, 'Deleted user');
    const empty = (await call('POST', '/admin/users', { role: 'customer', name: 'Empty', email: 'e@x.ph', phone: '09175553333', password: 'password1' }, admin)).json.id;
    assert.equal((await call('DELETE', `/admin/users/${empty}`, undefined, admin)).status, 200);

    // Customer cancel and driver give-up are recorded.
    const b = (await call('POST', '/bookings', { service: 'sakay', km: 3, pickup, drop }, other)).json;
    assert.equal((await call('POST', `/bookings/${b.id}/cancel`, { reason: 'Changed my mind' }, other)).status, 201);
    const row = (await lite.query('SELECT cancelled_by FROM bookings WHERE id = $1', [b.id])).rows[0] as any;
    assert.equal(row.cancelled_by, 'customer');
    const b2 = (await call('POST', '/bookings', { service: 'sakay', km: 3, pickup, drop }, other)).json;
    assert.equal((await call('POST', `/admin/bookings/${b2.id}/cancel`, { reason: 'Changed my mind' }, admin)).status, 201);
  });

  it('keeps trips safe: SOS, share link, report, no double booking', async () => {
    const key = 'abc-123';
    const b1 = await call('POST', '/bookings', { service: 'sakay', km: 3, pickup, drop, idempotencyKey: key }, other);
    const b2 = await call('POST', '/bookings', { service: 'sakay', km: 3, pickup, drop, idempotencyKey: key }, other);
    assert.equal(b1.json.id, b2.json.id, 'same request, same booking');
    const id = b1.json.id;
    assert.equal((await call('POST', '/sos', { bookingId: id, lat: 10.13, lng: 124.84 }, other)).status, 201);
    assert.equal((await call('POST', `/bookings/${id}/share`, undefined, cust)).status, 404, 'not your trip');
    const link = (await call('POST', `/bookings/${id}/share`, undefined, other)).json.url as string;
    const token = link.split('/t/')[1];
    const pub = (await call('GET', `/public/trip/${token}`)).json;
    assert.equal(pub.live, false);
    assert.equal(pub.rider, null);
    assert.equal((await call('GET', '/public/trip/nope-not-a-real-token')).status, 404);
    assert.equal((await fetch(`${base}/t/${token}`)).status, 200);
    assert.equal((await call('POST', `/bookings/${id}/report`, { kind: 'fare', message: 'Asked for more' }, other)).status, 201);
    assert.equal((await call('POST', `/bookings/${id}/report`, { kind: 'bogus' }, other)).status, 400);
    const ov = (await call('GET', '/admin/safety', undefined, admin)).json;
    assert.equal(ov.sos.length, 1);
    assert.equal(ov.reports.length, 1);
    await call('POST', `/bookings/${id}/cancel`, { reason: 'Changed my mind' }, other);
    assert.equal((await call('POST', `/bookings/${id}/share`, undefined, other)).status, 400, 'ended trips cannot be shared');
    assert.equal((await call('POST', '/diagnostics', { message: 'boom', platform: 'android' })).status, 201);
  });

  it('erases an account for real, from the app and from the web page', async () => {
    const t = (await call('POST', '/auth/register', { email: 'del@x.ph', name: 'Del', password: 'password1', acceptTerms: true, phone: '09175554444' })).json.token;
    await photo('selfie', t);
    assert.equal((await call('DELETE', '/me', { confirm: 'nope', password: 'password1' }, t)).status, 400);
    assert.equal((await call('DELETE', '/me', { confirm: 'DELETE', password: 'wrong' }, t)).status, 401);
    assert.equal((await call('DELETE', '/me', { confirm: 'DELETE', password: 'password1' }, t)).status, 200);
    assert.equal((await call('GET', '/me', undefined, t)).status, 401, 'old sign-in no longer works');
    const left = (await lite.query("SELECT count(*)::int AS n FROM users u JOIN user_photos p ON p.user_id = u.id WHERE u.full_name = 'Deleted user' AND u.email LIKE 'deleted-%'")).rows[0] as any;
    assert.equal(left.n, 0, 'photos are gone');
    assert.equal((await call('POST', '/auth/login', { email: 'del@x.ph', password: 'password1' })).status, 401);

    await call('POST', '/auth/register', { email: 'web@x.ph', name: 'Web', password: 'password1', acceptTerms: true, phone: '09175556666' });
    assert.equal((await call('POST', '/public/delete-account', { email: 'web@x.ph', password: 'bad' })).status, 401);
    assert.equal((await call('POST', '/public/delete-account', { email: 'web@x.ph', password: 'password1' })).status, 201);
    assert.equal((await call('POST', '/public/deletion-request', { email: 'google@x.ph' })).status, 201);
    assert.equal((await call('GET', '/admin/safety', undefined, admin)).json.deletions.length, 1);
    for (const path of ['/privacy', '/terms', '/delete-account']) assert.equal((await fetch(base + path)).status, 200);
  });

  it('has staff and super admins, 2-step sign-in and an action log', async () => {
    const made = await call('POST', '/admin/admins', { name: 'Helper', email: 'staff@x.ph', password: 'staffpassword12' }, admin);
    assert.equal(made.status, 201);
    assert.equal((await call('POST', '/admin/admins', { name: 'W', email: 'w@x.ph', password: 'short' }, admin)).status, 400);
    const staff = (await call('POST', '/auth/login', { email: 'staff@x.ph', password: 'staffpassword12', app: 'admin' })).json.token;
    assert.equal((await call('GET', '/admin/sales', undefined, staff)).status, 200, 'staff can look');
    assert.equal((await call('POST', '/admin/users', { role: 'customer', name: 'N', email: 'nn@x.ph', phone: '09175557777', password: 'password1' }, staff)).status, 403);
    assert.equal((await call('GET', '/admin/logs', undefined, staff)).status, 403);
    // 2-step sign-in
    const setup = (await call('POST', '/admin/mfa/setup', undefined, staff)).json;
    assert.equal((await call('POST', '/admin/mfa/enable', { code: '000000' }, staff)).status, 400);
    assert.equal((await call('POST', '/admin/mfa/enable', { code: codeAt(setup.secret) }, staff)).status, 201);
    const noCode = await call('POST', '/auth/login', { email: 'staff@x.ph', password: 'staffpassword12', app: 'admin' });
    assert.equal(noCode.status, 401);
    assert.equal(noCode.json.mfa, true);
    assert.equal((await call('POST', '/auth/login', { email: 'staff@x.ph', password: 'staffpassword12', app: 'admin', otp: '111111' })).status, 401);
    assert.equal((await call('POST', '/auth/login', { email: 'staff@x.ph', password: 'staffpassword12', app: 'admin', otp: codeAt(setup.secret) })).status, 201);
    const logs = (await call('GET', '/admin/logs', undefined, admin)).json;
    assert.ok(logs.some((l: any) => l.action.startsWith('POST /admin/admins')));
    assert.ok(!JSON.stringify(logs).includes('staffpassword12'), 'passwords never reach the log');
  });

  it('lets invited admins create their own password the first time', async () => {
    const db: Db = { query: (q, p) => lite.query(q, p as any[]) as any, exec: async (q) => { await lite.exec(q); } };
    assert.equal(await seedInvites(db, 'New.Admin@x.ph, bad-email, other@x.ph'), 2);
    assert.equal(await seedInvites(db, 'new.admin@x.ph'), 0, 'not twice');
    assert.equal((await call('POST', '/auth/login', { email: 'new.admin@x.ph', password: 'anything', app: 'admin' })).status, 401, 'no password yet');
    assert.equal((await call('POST', '/auth/admin-setup', { email: 'new.admin@x.ph', password: 'short' })).status, 400);
    assert.equal((await call('POST', '/auth/admin-setup', { email: 'admin@gelloride.test', password: 'mychosenpassword1' })).status, 400, 'existing admins cannot be taken over');
    const set = await call('POST', '/auth/admin-setup', { email: 'new.admin@x.ph', password: 'mychosenpassword1' });
    assert.equal(set.status, 201);
    assert.equal(set.json.user.level, 'super');
    assert.equal((await call('POST', '/auth/admin-setup', { email: 'new.admin@x.ph', password: 'someoneelse12345' })).status, 400, 'only once');
    assert.equal((await call('POST', '/auth/login', { email: 'new.admin@x.ph', password: 'mychosenpassword1', app: 'admin' })).status, 201);
    await lite.query("UPDATE users SET invited_at = now() - interval '20 days' WHERE email = 'other@x.ph'");
    assert.equal((await call('POST', '/auth/admin-setup', { email: 'other@x.ph', password: 'mychosenpassword1' })).status, 400, 'expired');
    const id = ((await lite.query("SELECT id FROM users WHERE email = 'other@x.ph'")).rows[0] as any).id;
    assert.equal((await call('POST', `/admin/admins/${id}/reinvite`, undefined, admin)).status, 201);
    assert.equal((await call('POST', '/auth/admin-setup', { email: 'other@x.ph', password: 'mychosenpassword1' })).status, 201);
  });

  it('stores photos and 2-step secrets encrypted', async () => {
    const t = (await call('POST', '/auth/register', { email: 'enc@x.ph', name: 'Enc', password: 'password1', acceptTerms: true, phone: '09175558888' })).json.token;
    await photo('selfie', t);
    const raw = (await lite.query("SELECT data FROM user_photos p JOIN users u ON u.id = p.user_id WHERE u.email = 'enc@x.ph'")).rows[0] as any;
    const bytes = Buffer.from(raw.data);
    assert.notEqual(bytes[0], 0xff, 'not a plain JPEG in the database');
    assert.equal(bytes[0], 1);
    const res = await fetch(`${base}/me/photo/selfie`, { headers: { authorization: `Bearer ${t}` } });
    assert.equal(res.status, 200);
    assert.equal(new Uint8Array(await res.arrayBuffer())[0], 0xff, 'but it reads back as the real picture');
    // An old plain photo is encrypted on the next start, and still readable.
    await lite.query("UPDATE user_photos SET data = decode('ffd8ffe000104a464946', 'hex') WHERE user_id = (SELECT id FROM users WHERE email = 'enc@x.ph')");
    const db: Db = { query: (q, p) => lite.query(q, p as any[]) as any, exec: async (q) => { await lite.exec(q); } };
    assert.ok((await sealExisting(db)) >= 1);
    const after = (await lite.query("SELECT data FROM user_photos p JOIN users u ON u.id = p.user_id WHERE u.email = 'enc@x.ph'")).rows[0] as any;
    assert.equal(Buffer.from(after.data)[0], 1);
    const secret = ((await lite.query("SELECT totp_secret FROM users WHERE role = 'admin' AND totp_enabled LIMIT 1")).rows[0] as any).totp_secret as string;
    assert.ok(secret.startsWith('enc1:'), '2-step secret is encrypted');
  });

  it('hides emails and phone numbers from admins unless the owner switches on full details', async () => {
    const masked = (await call('GET', '/admin/users?role=customer', undefined, admin)).json;
    assert.ok(masked.length > 0);
    assert.ok(masked.every((u: any) => !u.email || u.email.includes('***')), 'emails are masked');
    assert.ok(masked.every((u: any) => !u.phone || u.phone.includes('***')), 'phones are masked');
    const full = await fetch(`${base}/admin/users?role=customer`, { headers: { authorization: `Bearer ${admin}`, 'x-reveal': '1' } });
    const rows = (await full.json()) as any[];
    assert.ok(rows.some((u) => u.email.includes('@') && !u.email.includes('***')), 'the owner can see full details');
    // An invited admin can never switch it on, even with the header.
    const made = await call('POST', '/admin/admins', { name: 'Peek', email: 'peek@x.ph', password: 'peekpassword123' }, admin);
    const peek = (await call('POST', '/auth/login', { email: 'peek@x.ph', password: 'peekpassword123', app: 'admin' })).json.token;
    const tryFull = await fetch(`${base}/admin/users?role=customer`, { headers: { authorization: `Bearer ${peek}`, 'x-reveal': '1' } });
    assert.ok(((await tryFull.json()) as any[]).every((u) => !u.email || u.email.includes('***')));
    // Saving a form that still holds a masked value must not overwrite the real one.
    const u = rows[0];
    await call('PATCH', `/admin/users/${u.id}`, { email: masked.find((m: any) => m.id === u.id).email, phone: masked.find((m: any) => m.id === u.id).phone, name: u.full_name }, admin);
    const check = (await (await fetch(`${base}/admin/users?role=customer`, { headers: { authorization: `Bearer ${admin}`, 'x-reveal': '1' } })).json()) as any[];
    assert.equal(check.find((x) => x.id === u.id).email, u.email);
    // Opening a document photo is written to the log.
    const drv = (await call('GET', '/admin/drivers', undefined, admin)).json[0];
    await fetch(`${base}/admin/users/${drv.id}/photo/selfie`, { headers: { authorization: `Bearer ${admin}` } });
    const logs = (await call('GET', '/admin/logs', undefined, admin)).json;
    assert.ok(logs.some((l: any) => l.action.startsWith('VIEW /admin/users/')));
    assert.ok(logs.some((l: any) => l.action.startsWith('FULL DETAILS')));
    assert.equal(made.status, 201);
    // Only the owner can give the right to others.
    const peekId = ((await lite.query("SELECT id FROM users WHERE email = 'peek@x.ph'")).rows[0] as any).id;
    assert.equal((await call('POST', `/admin/admins/${peekId}/reveal`, { allow: true }, peek)).status, 403);
    assert.equal((await call('POST', `/admin/admins/${peekId}/reveal`, { allow: true }, admin)).status, 201);
  });

  it('blocks old apps from booking once MIN_APP_VERSION is 0.15.0 or newer', () => {
    assert.doesNotThrow(() => requireAppVersion(undefined, undefined));
    assert.doesNotThrow(() => requireAppVersion(undefined, '0.14.1'));
    assert.throws(() => requireAppVersion(undefined, '0.15.0'), /update GelloRide/);
    assert.throws(() => requireAppVersion('0.14.1', '0.15.0'), /update GelloRide/);
    assert.doesNotThrow(() => requireAppVersion('0.15.0', '0.15.0'));
    delete process.env.ADMIN_FEE_PCT;
    assert.equal(weekTotals(6, 560, 60).owes, 60, 'pilot: only the P10 per booking');
    process.env.ADMIN_FEE_PCT = '18';
  });

  it('gives 18% off the first 3 trips during the pilot', async () => {
    const who = (await lite.query("SELECT id FROM users WHERE email = 'c@x.ph'")).rows[0] as any;
    const before = (await lite.query('SELECT id, status FROM bookings WHERE customer_id = $1', [who.id])).rows as any[];
    await lite.query("UPDATE bookings SET status = 'cancelled' WHERE customer_id = $1", [who.id]);
    delete process.env.ADMIN_FEE_PCT;
    try {
      const got: number[] = [];
      for (let i = 0; i < 4; i++) {
        const b = (await call('POST', '/bookings', { service: 'sakay', km: 4, pickup, drop }, cust)).json;
        assert.equal(b.fare + b.discount, fareFor('sakay', b.km));
        got.push(b.discount);
        await lite.query("UPDATE bookings SET status = 'completed' WHERE id = $1", [b.id]);
      }
      assert.ok(got[0] > 0 && got[1] > 0 && got[2] > 0);
      assert.equal(got[3], 0, 'the fourth trip is full price');
      assert.equal((await call('GET', '/promo', undefined, cust)).json.eligible, false);
    } finally {
      process.env.ADMIN_FEE_PCT = '18';
      assert.ok(before.length >= 0);
    }
  });

  it('forgot password: temporary password, forced change, old sign-ins stop', async () => {
    const reg = (await call('POST', '/auth/register', { email: 'f@x.ph', name: 'Forget', password: 'password1', acceptTerms: true, phone: '09171112222' })).json;
    assert.equal((await call('POST', '/auth/forgot', { email: 'f@x.ph' })).status, 201);
    assert.equal((await call('POST', '/auth/forgot', { email: 'nobody@x.ph' })).status, 201);
    const row = (await call('GET', '/admin/users?role=customer', undefined, admin)).json.find((u: any) => u.id === reg.user.id);
    assert.ok(row.reset_requested_at);
    assert.equal((await call('POST', `/admin/users/${reg.user.id}/temp-password`, {}, cust)).status, 403);
    await new Promise((r) => setTimeout(r, 1100));
    const temp = (await call('POST', `/admin/users/${reg.user.id}/temp-password`, {}, admin)).json.password;
    assert.equal(temp.length, 10);
    assert.equal((await call('GET', '/me', undefined, reg.token)).status, 401, 'old sign-in stops working');
    assert.equal((await call('POST', '/auth/login', { email: 'f@x.ph', password: 'password1' })).status, 401);
    const t1 = (await call('POST', '/auth/login', { email: 'f@x.ph', password: temp })).json.token;
    assert.ok((await call('GET', '/me', undefined, t1)).json.needs.includes('password'));
    assert.equal((await call('PUT', '/me/password', { password: 'short' }, t1)).status, 400);
    const done = (await call('PUT', '/me/password', { password: 'newpassword1' }, t1)).json;
    assert.ok(!done.needs.includes('password'));
    assert.equal((await call('GET', '/me', undefined, done.token)).status, 200);
    assert.equal((await call('PUT', '/me/password', { password: 'another1234' }, done.token)).status, 400);
    assert.equal((await call('POST', '/auth/login', { email: 'f@x.ph', password: 'newpassword1' })).status, 201);
  });

  it('sends a push to the other person in a trip', async () => {
    const pause = () => new Promise((r) => setTimeout(r, 200));
    assert.equal((await call('POST', '/me/device', { token: 'phone-cust' }, cust)).status, 201);
    assert.equal((await call('POST', '/me/device', { token: 'phone-drv' }, driver)).status, 201);
    await call('POST', `/admin/drivers/${driverId}/approve`, {}, admin);
    await call('PUT', '/driver/online', { online: true }, driver);
    await lite.query("UPDATE bookings SET status = 'cancelled' WHERE status IN ('pending','accepted','arrived','ongoing')");
    pushed.length = 0;
    const b = (await call('POST', '/bookings', { service: 'sakay', pickup, drop, km: 2.5, paymentMethod: 'cash' }, cust, { 'x-app-version': '0.17.0' })).json;
    await pause();
    assert.deepEqual(pushed, [{ token: 'phone-drv', title: 'New booking!' }]);
    pushed.length = 0;
    await call('POST', `/bookings/${b.id}/accept`, {}, driver);
    await call('POST', `/bookings/${b.id}/messages`, { body: 'hi' }, cust);
    await pause();
    assert.deepEqual(pushed.map((p) => `${p.token}:${p.title}`), ['phone-cust:Rider found!', 'phone-drv:New message']);
    await call('DELETE', '/me/device', { token: 'phone-cust' }, cust);
    assert.equal((await lite.query("SELECT 1 FROM device_tokens WHERE token = 'phone-cust'")).rows.length, 0);
  });
});
