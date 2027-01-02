import { randomInt } from 'node:crypto';
import { BadRequestException, Body, ConflictException, Controller, Delete, Get, Inject, Injectable, NotFoundException, Param, Patch, Post, Query, Req } from '@nestjs/common';
import { adminFeePct, isPeriod, Period, PERIOD_LENGTH, periodStart, weekTotals } from './rates';
import * as bcrypt from 'bcryptjs';
import { phoneOf, plateOf, text } from './auth';
import { Db } from './db';
import { AuthUser, Roles, Super, UUID, forgetUser } from './security';
import { SafetyService } from './safety';
import { PushService } from './push';

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const TZ = 'Asia/Manila';

@Injectable()
export class AdminService {
  constructor(@Inject('DB') private readonly db: Db, private readonly safety: SafetyService, private readonly push: PushService) {}

  /** How full the database is, so the admins know when to upgrade the plan. DB_LIMIT_MB is 500 on Supabase Free, 8192 on Pro. */
  async storage() {
    const limitMb = Math.max(1, Number(process.env.DB_LIMIT_MB) || 500);
    let usedMb: number | null = null;
    try {
      const r = await this.db.query('SELECT pg_database_size(current_database())::float8 AS b');
      usedMb = Math.round(((r.rows[0] as any).b / 1048576) * 10) / 10;
    } catch {
      usedMb = null; // not available on every database
    }
    const pct = usedMb == null ? null : Math.round((usedMb / limitMb) * 100);
    const level = pct == null ? 'unknown' : pct >= 90 ? 'urgent' : pct >= 70 ? 'plan' : 'ok';
    return { usedMb, limitMb, pct, level };
  }

  async stats() {
    const q = async (sql: string) => (await this.db.query(sql)).rows;
    const [counts] = await q(
      `SELECT (SELECT count(*)::int FROM users WHERE role = 'customer') AS customers,
              (SELECT count(*)::int FROM drivers WHERE status = 'approved') AS drivers,
              (SELECT count(*)::int FROM drivers WHERE status = 'pending') AS drivers_waiting,
              (SELECT count(*)::int FROM drivers WHERE online AND status = 'approved') AS drivers_online,
              (SELECT COALESCE(sum(fare), 0)::int FROM bookings WHERE status = 'completed') AS fares_completed,
              (SELECT COALESCE(sum(fare), 0)::int FROM bookings WHERE status = 'completed' AND payment_status = 'paid' AND payment_method <> 'cash') AS online_paid,
              (SELECT count(*)::int FROM bookings WHERE status = 'cancelled' AND payment_status = 'paid') AS refunds_due,
              (SELECT count(*)::int FROM bookings WHERE payment_status = 'review') AS payments_to_review`,
    );
    const byStatus = await q('SELECT status, count(*)::int AS n FROM bookings GROUP BY status ORDER BY status');
    return { ...counts, bookings_by_status: byStatus };
  }

  async drivers(status?: string) {
    const ok = ['pending', 'approved', 'suspended'];
    if (status && !ok.includes(status)) throw new BadRequestException('Unknown status.');
    const r = await this.db.query(
      `SELECT u.id, u.full_name, u.email, u.phone, u.reset_requested_at, d.status, d.online, d.vehicle, d.plate, d.color, d.created_at,
         EXISTS (SELECT 1 FROM user_photos p WHERE p.user_id = u.id AND p.kind = 'orcr') AS has_orcr,
         EXISTS (SELECT 1 FROM user_photos p WHERE p.user_id = u.id AND p.kind = 'valid_id') AS has_valid_id,
         EXISTS (SELECT 1 FROM user_photos p WHERE p.user_id = u.id AND p.kind = 'selfie') AS has_selfie,
         EXISTS (SELECT 1 FROM user_photos p WHERE p.user_id = u.id AND p.kind = 'license') AS has_license
       FROM drivers d JOIN users u ON u.id = d.user_id
       WHERE ($1::text IS NULL OR d.status = $1) ORDER BY d.created_at DESC LIMIT 200`,
      [status ?? null],
    );
    return r.rows;
  }


  /** Sales for the dashboard: totals, a day-by-day chart, and who earned what. */
  async sales(daysRaw?: string) {
    const days = Math.min(90, Math.max(7, Number(daysRaw) || 30));
    const since = `(now() AT TIME ZONE '${TZ}')::date - ${days - 1}`;
    const rows = async (sql: string, p: unknown[] = []) => (await this.db.query(sql, p)).rows;
    const daily = await rows(
      `SELECT ((created_at AT TIME ZONE '${TZ}')::date)::text AS day, count(*)::int AS trips, COALESCE(sum(fare),0)::int AS sales
       FROM bookings WHERE status = 'completed' AND (created_at AT TIME ZONE '${TZ}')::date >= ${since} GROUP BY 1 ORDER BY 1`,
    );
    const byDay = new Map(daily.map((r: any) => [r.day, r]));
    const series: { day: string; trips: number; sales: number }[] = [];
    const today = new Date(Date.now() + 8 * 3600 * 1000);
    for (let i = days - 1; i >= 0; i--) {
      const d = new Date(today.getTime() - i * 86400000).toISOString().slice(0, 10);
      const r: any = byDay.get(d);
      series.push({ day: d, trips: r?.trips ?? 0, sales: r?.sales ?? 0 });
    }
    const [t] = await rows(
      `SELECT
         COALESCE(sum(fare) FILTER (WHERE (created_at AT TIME ZONE '${TZ}')::date = (now() AT TIME ZONE '${TZ}')::date),0)::int AS today,
         COALESCE(sum(fare) FILTER (WHERE (created_at AT TIME ZONE '${TZ}')::date >= (now() AT TIME ZONE '${TZ}')::date - 6),0)::int AS week,
         COALESCE(sum(fare) FILTER (WHERE (created_at AT TIME ZONE '${TZ}')::date >= (now() AT TIME ZONE '${TZ}')::date - 29),0)::int AS month,
         COALESCE(sum(fare),0)::int AS all_time,
         count(*)::int AS trips_all,
         COALESCE(round(avg(fare))::int,0) AS avg_fare,
         COALESCE(round(avg(km)::numeric,1)::float8,0) AS avg_km
       FROM bookings WHERE status = 'completed'`,
    );
    const [f] = await rows(
      `SELECT count(*)::int AS booked, count(*) FILTER (WHERE status = 'completed')::int AS completed,
              count(*) FILTER (WHERE status = 'cancelled')::int AS cancelled
       FROM bookings WHERE (created_at AT TIME ZONE '${TZ}')::date >= ${since}`,
    );
    const byService = await rows(
      `SELECT service, count(*)::int AS trips, COALESCE(sum(fare),0)::int AS sales FROM bookings
       WHERE status = 'completed' AND (created_at AT TIME ZONE '${TZ}')::date >= ${since} GROUP BY service ORDER BY sales DESC`,
    );
    const byPayment = await rows(
      `SELECT payment_method AS method, count(*)::int AS trips, COALESCE(sum(fare),0)::int AS sales FROM bookings
       WHERE status = 'completed' AND (created_at AT TIME ZONE '${TZ}')::date >= ${since} GROUP BY 1 ORDER BY sales DESC`,
    );
    const topDrivers = await rows(
      `SELECT u.id, u.full_name, count(*)::int AS trips, COALESCE(sum(b.fare),0)::int AS sales,
              round(avg(b.rating)::numeric, 2)::float8 AS rating
       FROM bookings b JOIN users u ON u.id = b.driver_id
       WHERE b.status = 'completed' AND (b.created_at AT TIME ZONE '${TZ}')::date >= ${since}
       GROUP BY u.id, u.full_name ORDER BY sales DESC LIMIT 5`,
    );
    return { days, series, totals: t, funnel: f, byService, byPayment, topDrivers };
  }

  /** Riders with low stars or who keep giving up jobs, and customers who cancel a lot. */
  async monitoring() {
    const rows = async (sql: string) => (await this.db.query(sql)).rows;
    const lowRiders = await rows(
      `SELECT u.id, u.full_name, u.phone, d.status, count(b.rating)::int AS ratings, round(avg(b.rating)::numeric, 2)::float8 AS avg_rating,
              count(*) FILTER (WHERE b.rating <= 2)::int AS bad_ratings,
              (SELECT count(*)::int FROM driver_dropouts x WHERE x.driver_id = u.id AND x.at > now() - interval '30 days') AS dropouts_30d
       FROM drivers d JOIN users u ON u.id = d.user_id JOIN bookings b ON b.driver_id = u.id AND b.rating IS NOT NULL
       GROUP BY u.id, u.full_name, u.phone, d.status
       HAVING count(b.rating) >= 3 AND avg(b.rating) < 4 ORDER BY avg(b.rating) ASC LIMIT 50`,
    );
    const dropouts = await rows(
      `SELECT u.id, u.full_name, u.phone, d.status, count(*)::int AS dropouts_30d
       FROM driver_dropouts x JOIN users u ON u.id = x.driver_id JOIN drivers d ON d.user_id = u.id
       WHERE x.at > now() - interval '30 days' GROUP BY u.id, u.full_name, u.phone, d.status
       HAVING count(*) >= 3 ORDER BY count(*) DESC LIMIT 50`,
    );
    const cancellers = await rows(
      `SELECT u.id, u.full_name, u.phone, u.blocked, count(*)::int AS bookings_30d,
              count(*) FILTER (WHERE b.status = 'cancelled')::int AS cancels_30d,
              count(*) FILTER (WHERE b.status = 'cancelled' AND b.cancelled_after_accept)::int AS after_accept,
              round(100.0 * count(*) FILTER (WHERE b.status = 'cancelled') / count(*))::int AS cancel_pct
       FROM users u JOIN bookings b ON b.customer_id = u.id AND b.created_at > now() - interval '30 days'
       WHERE u.role = 'customer' GROUP BY u.id, u.full_name, u.phone, u.blocked
       HAVING count(*) FILTER (WHERE b.status = 'cancelled') >= 3
           OR (count(*) >= 3 AND 100.0 * count(*) FILTER (WHERE b.status = 'cancelled') / count(*) >= 40)
       ORDER BY cancels_30d DESC LIMIT 50`,
    );
    return { rule: { minRatings: 3, lowBelow: 4, cancels: 3, cancelPct: 40, dropouts: 3, days: 30 }, lowRiders, dropouts, cancellers };
  }

  async users(role?: string, q?: string) {
    if (role && !['customer', 'driver'].includes(role)) throw new BadRequestException('Unknown role.');
    const like = q ? `%${q.toLowerCase().slice(0, 60)}%` : null;
    return (
      await this.db.query(
        `SELECT u.id, u.role, u.full_name, u.email, u.phone, u.blocked, u.created_at, u.reset_requested_at,
           (SELECT count(*)::int FROM bookings b WHERE b.customer_id = u.id OR b.driver_id = u.id) AS bookings,
           (SELECT count(*)::int FROM bookings b WHERE b.customer_id = u.id AND b.status = 'cancelled') AS cancels,
           EXISTS (SELECT 1 FROM user_photos p WHERE p.user_id = u.id AND p.kind = 'selfie') AS has_selfie
         FROM users u WHERE u.role <> 'admin' AND ($1::text IS NULL OR u.role = $1)
           AND ($2::text IS NULL OR lower(u.full_name) LIKE $2 OR lower(u.email) LIKE $2 OR u.phone LIKE $2)
         ORDER BY u.reset_requested_at DESC NULLS LAST, u.created_at DESC LIMIT 200`,
        [role ?? null, like],
      )
    ).rows;
  }

  async createUser(b: any) {
    const role = b.role;
    if (role !== 'customer' && role !== 'driver') throw new BadRequestException('Choose customer or driver.');
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    if (!EMAIL.test(email)) throw new BadRequestException('Enter a valid email.');
    const password = text(b.password, 200, 'Password')!;
    if (password.length < 8) throw new BadRequestException('Password needs at least 8 characters.');
    const name = text(b.name, 100, 'Full name')!;
    const phone = phoneOf(b.phone);
    const plate = role === 'driver' ? plateOf(b.plate, true) : null;
    const vehicle = role === 'driver' ? text(b.vehicle, 60, 'Motorcycle model') : null;
    const color = role === 'driver' ? text(b.color, 30, 'Motorcycle color') : null;
    const hash = await bcrypt.hash(password, 12);
    let row: any;
    try {
      row = (await this.db.query('INSERT INTO users (email, password_hash, full_name, phone, role) VALUES ($1,$2,$3,$4,$5) RETURNING id', [email, hash, name, phone, role])).rows[0];
    } catch (e: any) {
      if (e?.code === '23505' || /unique|duplicate/i.test(String(e?.message))) throw new ConflictException('That email already has an account.');
      throw e;
    }
    if (role === 'driver') await this.db.query('INSERT INTO drivers (user_id, vehicle, plate, color) VALUES ($1,$2,$3,$4)', [row.id, vehicle, plate, color]);
    return { id: row.id };
  }

  async updateUser(id: string, b: any) {
    if (!UUID.test(id)) throw new NotFoundException();
    const u = (await this.db.query('SELECT role FROM users WHERE id = $1', [id])).rows[0];
    if (!u || u.role === 'admin') throw new NotFoundException('User not found.');
    const sets: string[] = [];
    const vals: unknown[] = [];
    const set = (col: string, v: unknown) => { vals.push(v); sets.push(`${col} = $${vals.length}`); };
    if (b.name !== undefined) set('full_name', text(b.name, 100, 'Full name'));
    // A masked value (it has a star) comes from a form that was not changed; never save it.
    const masked = (v: unknown) => typeof v === 'string' && v.includes('*');
    if (b.email !== undefined && !masked(b.email)) {
      const e = String(text(b.email, 200, 'Email')).toLowerCase();
      if (!EMAIL.test(e)) throw new BadRequestException('Enter a valid email.');
      set('email', e);
    }
    if (b.phone !== undefined && !masked(b.phone)) set('phone', phoneOf(b.phone));
    if (b.blocked !== undefined) set('blocked', b.blocked === true);
    if (b.password) {
      const pw = text(b.password, 200, 'Password')!;
      if (pw.length < 8) throw new BadRequestException('Password needs at least 8 characters.');
      set('password_hash', await bcrypt.hash(pw, 12));
      set('password_changed_at', new Date());
      set('must_change_password', false);
      set('reset_requested_at', null);
    }
    try {
      if (sets.length) await this.db.query(`UPDATE users SET ${sets.join(', ')} WHERE id = $${vals.length + 1}`, [...vals, id]);
    } catch (e: any) {
      if (e?.code === '23505' || /unique|duplicate/i.test(String(e?.message))) throw new ConflictException('That email already has an account.');
      throw e;
    }
    forgetUser(id);
    if (b.password || b.blocked === true) await this.db.query('DELETE FROM device_tokens WHERE user_id = $1', [id]);
    if (u.role === 'driver' && (b.plate !== undefined || b.vehicle !== undefined || b.color !== undefined)) {
      const cur = (await this.db.query('SELECT plate, vehicle, color FROM drivers WHERE user_id = $1', [id])).rows[0] ?? {};
      await this.db.query('UPDATE drivers SET plate = $1, vehicle = $2, color = $3 WHERE user_id = $4', [
        b.plate !== undefined ? plateOf(b.plate, true) : cur.plate,
        b.vehicle !== undefined ? text(b.vehicle, 60, 'Motorcycle model') : cur.vehicle,
        b.color !== undefined ? text(b.color, 30, 'Motorcycle color') : cur.color,
        id,
      ]);
    }
    if (b.blocked === true && u.role === 'driver') await this.db.query("UPDATE drivers SET online = false, status = 'suspended' WHERE user_id = $1", [id]);
    return { id };
  }

  /** Forgot password: a one-time password the person must change after signing in. Shown to the admin only once. */
  async tempPassword(id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const abc = 'abcdefghjkmnpqrstuvwxyz23456789';
    const password = Array.from({ length: 10 }, () => abc[randomInt(abc.length)]).join('');
    const r = await this.db.query(
      "UPDATE users SET password_hash = $1, must_change_password = true, password_changed_at = now(), reset_requested_at = NULL WHERE id = $2 AND role <> 'admin' AND deleted_at IS NULL RETURNING id",
      [await bcrypt.hash(password, 12), id],
    );
    if (!r.rows.length) throw new NotFoundException('User not found.');
    forgetUser(id);
    await this.db.query('DELETE FROM device_tokens WHERE user_id = $1', [id]);
    return { password };
  }

  async deleteUser(id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const u = (await this.db.query('SELECT role FROM users WHERE id = $1', [id])).rows[0];
    if (!u || u.role === 'admin') throw new NotFoundException('User not found.');
    const n = (await this.db.query('SELECT count(*)::int AS n FROM bookings WHERE customer_id = $1 OR driver_id = $1', [id])).rows[0].n;
    if (n > 0) {
      // Trip and fare records stay for the books, but the person's data is erased.
      const open = await this.db.query("SELECT 1 FROM bookings WHERE (customer_id = $1 OR driver_id = $1) AND status IN ('pending','accepted','arrived','ongoing') LIMIT 1", [id]);
      if (open.rows.length) throw new BadRequestException('This person has an open trip. Cancel it first.');
      await this.safety.erase(id);
      return { id, erased: true };
    }
    await this.db.query('DELETE FROM users WHERE id = $1', [id]);
    return { id };
  }

  async cancelBooking(id: string, reason?: unknown) {
    if (!UUID.test(id)) throw new NotFoundException();
    const why = typeof reason === 'string' && reason.trim() ? reason.trim().slice(0, 200) : 'Cancelled by admin';
    const r = await this.db.query(
      "UPDATE bookings SET cancelled_after_accept = (driver_id IS NOT NULL), cancelled_by = 'admin', cancel_reason = $2, status = 'cancelled', updated_at = now() WHERE id = $1 AND status IN ('pending','accepted','arrived','ongoing') RETURNING id, customer_id, driver_id",
      [id, why],
    );
    if (!r.rows.length) throw new BadRequestException('This booking is already finished.');
    await this.db.query('DELETE FROM messages WHERE booking_id = $1', [id]);
    const c = r.rows[0] as any;
    for (const who of [c.customer_id, c.driver_id]) this.push.toUser(who, 'Booking cancelled', 'GelloRide cancelled this booking.');
    return { id, status: 'cancelled' };
  }

  async setDriver(id: string, status: 'approved' | 'suspended') {
    if (!UUID.test(id)) throw new NotFoundException();
    if (status === 'approved') {
      const c = (await this.db.query(
        `SELECT u.phone, d.plate, d.vehicle, d.color,
           (SELECT count(*)::int FROM user_photos p WHERE p.user_id = u.id AND p.kind IN ('selfie','license','orcr','valid_id')) AS photos
         FROM drivers d JOIN users u ON u.id = d.user_id WHERE d.user_id = $1`,
        [id],
      )).rows[0];
      if (c && (!c.phone || !c.plate || !c.vehicle || !c.color || c.photos < 4)) {
        throw new BadRequestException('This driver has not finished the profile (mobile, motorcycle, plate, selfie, license, OR/CR and valid ID).');
      }
    }
    const r = await this.db.query(
      'UPDATE drivers SET status = $1, online = CASE WHEN $1 = \'approved\' THEN online ELSE false END WHERE user_id = $2 RETURNING user_id',
      [status, id],
    );
    if (!r.rows.length) throw new NotFoundException('Driver not found.');
    return { id, status };
  }

  /** Bookings, newest first. `flag=refund` lists cancelled trips that were already paid online. */
  async bookings(flag?: string) {
    const where =
      flag === 'refund' ? "WHERE b.status = 'cancelled' AND b.payment_status = 'paid'" : flag === 'review' ? "WHERE b.payment_status = 'review'" : '';
    return (
      await this.db.query(
        `SELECT b.*, u.full_name AS customer_name, dr.full_name AS driver_name FROM bookings b JOIN users u ON u.id = b.customer_id LEFT JOIN users dr ON dr.id = b.driver_id ${where} ORDER BY b.created_at DESC LIMIT 200`,
      )
    ).rows;
  }

  /** Every rider's completed trips for one week (Monday to Sunday, Philippine time) with GelloRide's cut. */
  async earnings(back: number, periodIn?: string) {
    const period: Period = isPeriod(periodIn) ? periodIn : 'week';
    const b = Math.min(Math.max(Math.floor(back), 0), 365);
    const start = periodStart(period, b);
    const rows = (
      await this.db.query(
        `SELECT b.driver_id AS id, u.full_name, count(*)::int AS trips, sum(b.fare)::int AS fares, sum(b.service_fee)::int AS fees, sum(b.discount)::int AS disc
         FROM bookings b JOIN users u ON u.id = b.driver_id
         WHERE b.status = 'completed' AND NOT b.is_test
           AND (b.updated_at AT TIME ZONE 'Asia/Manila') >= $1::timestamp
           AND (b.updated_at AT TIME ZONE 'Asia/Manila') < $1::timestamp + $2::interval
         GROUP BY b.driver_id, u.full_name ORDER BY fares DESC`,
        [start, PERIOD_LENGTH[period]],
      )
    ).rows as any[];
    const riders = rows.map((r) => ({ id: r.id, name: r.full_name, ...weekTotals(r.trips, r.fares, r.fees, r.disc) }));
    const total = riders.reduce(
      (t, r) => weekTotalsAdd(t, r),
      { trips: 0, fares: 0, serviceFees: 0, income: 0, adminFee: 0, keep: 0, owes: 0, discounts: 0 },
    );
    // Rides marked as test are left out of the money above but listed here, with the reason, so they can be checked.
    const tests = (
      await this.db.query(
        `SELECT b.id, b.fare, b.discount, b.test_reason, b.test_marked_at, dr.full_name AS driver_name, a.full_name AS marked_by
         FROM bookings b LEFT JOIN users dr ON dr.id = b.driver_id LEFT JOIN users a ON a.id = b.test_marked_by
         WHERE b.status = 'completed' AND b.is_test
           AND (b.updated_at AT TIME ZONE 'Asia/Manila') >= $1::timestamp
           AND (b.updated_at AT TIME ZONE 'Asia/Manila') < $1::timestamp + $2::interval
         ORDER BY b.updated_at DESC`,
        [start, PERIOD_LENGTH[period]],
      )
    ).rows;
    return { period, weekStart: start, start, adminFeePct: adminFeePct(), riders, total, tests };
  }

  /** Mark a finished ride as a test (or put it back). A reason is required and is kept with who marked it and when. */
  async markTest(admin: AuthUser, id: string, isTest: unknown, reason: unknown) {
    if (!UUID.test(id)) throw new NotFoundException();
    const on = isTest !== false;
    const why = typeof reason === 'string' ? reason.trim() : '';
    if (why.length < 5) throw new BadRequestException('Please write the reason (at least 5 letters).');
    if (why.length > 300) throw new BadRequestException('The reason is too long.');
    const r = await this.db.query(
      `UPDATE bookings SET is_test = $2, test_reason = $3, test_marked_by = $4, test_marked_at = now()
       WHERE id = $1 AND status = 'completed' RETURNING id, is_test, test_reason`,
      [id, on, (on ? '' : 'PUT BACK: ') + why, admin.id],
    );
    if (!r.rows.length) throw new BadRequestException('Only finished rides can be marked as a test.');
    return r.rows[0];
  }

  async markRefunded(id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const r = await this.db.query(
      "UPDATE bookings SET payment_status = 'refunded', updated_at = now() WHERE id = $1 AND status = 'cancelled' AND payment_status IN ('paid','review') RETURNING id",
      [id],
    );
    if (!r.rows.length) throw new BadRequestException('Nothing to refund on this booking.');
    return { id, payment_status: 'refunded' };
  }
}

@Controller('admin')
@Roles('admin')
export class AdminController {
  constructor(private readonly s: AdminService) {}
  @Get('storage') storage() { return this.s.storage(); }
  @Get('stats') stats() { return this.s.stats(); }
  @Get('drivers') drivers(@Query('status') status?: string) { return this.s.drivers(status); }
  @Post('drivers/:id/approve') approve(@Param('id') id: string) { return this.s.setDriver(id, 'approved'); }
  @Post('drivers/:id/suspend') suspend(@Param('id') id: string) { return this.s.setDriver(id, 'suspended'); }
  @Get('sales') sales(@Query('days') days?: string) { return this.s.sales(days); }
  @Get('monitoring') monitoring() { return this.s.monitoring(); }
  @Get('users') users(@Query('role') role?: string, @Query('q') q?: string) { return this.s.users(role, q); }
  @Super() @Post('users') createUser(@Body() b: any) { return this.s.createUser(b ?? {}); }
  @Super() @Patch('users/:id') updateUser(@Param('id') id: string, @Body() b: any) { return this.s.updateUser(id, b ?? {}); }
  @Super() @Post('users/:id/temp-password') tempPassword(@Param('id') id: string) { return this.s.tempPassword(id); }
  @Super() @Delete('users/:id') deleteUser(@Param('id') id: string) { return this.s.deleteUser(id); }
  @Post('bookings/:id/cancel') cancelBooking(@Param('id') id: string, @Body() b: any) { return this.s.cancelBooking(id, b?.reason); }
  @Get('earnings') earnings(@Query('back') back?: string, @Query('period') period?: string) { return this.s.earnings(Number(back) || 0, period); }
  @Get('bookings') bookings(@Query('flag') flag?: string) { return this.s.bookings(flag); }
  @Post('bookings/:id/test') test(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.markTest(r.user, id, b?.isTest, b?.reason); }
  @Post('bookings/:id/refunded') refunded(@Param('id') id: string) { return this.s.markRefunded(id); }
}

const weekTotalsAdd = (t: any, r: any) => ({
  trips: t.trips + r.trips,
  fares: t.fares + r.fares,
  serviceFees: t.serviceFees + r.serviceFees,
  income: t.income + r.income,
  adminFee: t.adminFee + r.adminFee,
  keep: t.keep + r.keep,
  owes: t.owes + r.owes,
  discounts: t.discounts + r.discounts,
});
