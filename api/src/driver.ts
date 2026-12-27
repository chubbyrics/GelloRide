import { BadRequestException, Body, Controller, ForbiddenException, Get, Inject, Injectable, Put, Query, Req } from '@nestjs/common';
import { Db } from './db';
import { ADMIN_FEE_PCT, haversineKm, isPeriod, Period, periodStart, weekTotals } from './rates';
import { AuthUser, Roles } from './security';

@Injectable()
export class DriverService {
  constructor(@Inject('DB') private readonly db: Db) {}

  /** The rider's own totals per day, week (Mon to Sun) or month: collected, income, GelloRide's 18%, what the rider keeps. Newest first. */
  async earnings(user: AuthUser, periodIn?: string) {
    const period: Period = isPeriod(periodIn) ? periodIn : 'week';
    const count = { day: 14, week: 8, month: 6 }[period];
    const first = periodStart(period, count - 1);
    const rows = (
      await this.db.query(
        `SELECT to_char(date_trunc($3::text, b.updated_at AT TIME ZONE 'Asia/Manila'), 'YYYY-MM-DD') AS k,
                count(*)::int AS trips, sum(b.fare)::int AS fares, sum(b.service_fee)::int AS fees, sum(b.discount)::int AS disc
         FROM bookings b
         WHERE b.driver_id = $1 AND b.status = 'completed' AND NOT b.is_test
           AND (b.updated_at AT TIME ZONE 'Asia/Manila') >= $2::timestamp
         GROUP BY 1`,
        [user.id, first, period],
      )
    ).rows as any[];
    const byKey = new Map(rows.map((r) => [r.k, r]));
    const out = [];
    for (let back = 0; back < count; back++) {
      const k = periodStart(period, back);
      const r = byKey.get(k);
      out.push({ start: k, week: k, ...weekTotals(r?.trips ?? 0, r?.fares ?? 0, r?.fees ?? 0, r?.disc ?? 0) });
    }
    // `weeks` is kept so earlier app versions still work.
    return { adminFeePct: ADMIN_FEE_PCT, period, rows: out, weeks: period === 'week' ? out : [] };
  }

  async profile(user: AuthUser) {
    const r = await this.db.query('SELECT status, online, vehicle, plate, lat, lng, location_at FROM drivers WHERE user_id = $1', [user.id]);
    if (!r.rows.length) throw new ForbiddenException('No driver profile.');
    const s = (
      await this.db.query(
        `SELECT count(*) FILTER (WHERE status = 'completed')::int AS trips,
                COALESCE(sum(fare) FILTER (WHERE status = 'completed'), 0)::int AS earnings,
                round(avg(rating)::numeric, 2)::float8 AS rating
         FROM bookings WHERE driver_id = $1`,
        [user.id],
      )
    ).rows[0];
    return { ...r.rows[0], ...s };
  }

  async setOnline(user: AuthUser, online: unknown) {
    if (typeof online !== 'boolean') throw new BadRequestException('online must be true or false.');
    const d = (await this.db.query('SELECT status FROM drivers WHERE user_id = $1', [user.id])).rows[0];
    if (!d) throw new ForbiddenException('No driver profile.');
    if (online && d.status !== 'approved') throw new ForbiddenException('Your driver account is not approved yet.');
    await this.db.query('UPDATE drivers SET online = $1 WHERE user_id = $2', [online, user.id]);
    return { online };
  }

  /** Called every few seconds by the rider app. */
  async setLocation(user: AuthUser, b: any) {
    const { lat, lng } = b ?? {};
    if (typeof lat !== 'number' || typeof lng !== 'number' || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
      throw new BadRequestException('Location is invalid.');
    }
    const prev = (await this.db.query('SELECT lat, lng, location_at FROM drivers WHERE user_id = $1', [user.id])).rows[0];
    const r = await this.db.query(
      "UPDATE drivers SET lat = $1, lng = $2, location_at = now() WHERE user_id = $3 AND status = 'approved' RETURNING user_id",
      [lat, lng, user.id],
    );
    if (!r.rows.length) throw new ForbiddenException('Your driver account is not approved yet.');
    // The trip meter: add the distance moved since the last fix while a trip is running.
    if (prev?.lat != null && prev.location_at) {
      const km = haversineKm(prev.lat, prev.lng, lat, lng);
      const secs = (Date.now() - new Date(prev.location_at).getTime()) / 1000;
      // Ignore GPS noise (a weak fix, or movement smaller than the fix's own error)
      // and jumps (faster than about 150 km/h). Without this, a rider standing
      // still indoors can "drive" several km on the meter.
      const acc = typeof b.accuracy === 'number' && b.accuracy >= 0 ? b.accuracy : 0;
      const noise = Math.max(0.015, acc / 1000);
      if (acc <= 50 && km >= noise && secs > 0 && (km * 1000) / secs < 42) {
        await this.db.query("UPDATE bookings SET trip_km = trip_km + $1 WHERE driver_id = $2 AND status = 'ongoing'", [km, user.id]);
      }
    }
    await this.db.query(
      `INSERT INTO trip_points (booking_id, lat, lng)
       SELECT id, $1, $2 FROM bookings WHERE driver_id = $3 AND status IN ('accepted','arrived','ongoing')`,
      [lat, lng, user.id],
    );
    return { ok: true };
  }
}

@Controller('driver')
@Roles('driver')
export class DriverController {
  constructor(private readonly s: DriverService) {}
  @Get('earnings') earnings(@Req() r: any, @Query('period') period?: string) { return this.s.earnings(r.user, period); }
  @Get('me') me(@Req() r: any) { return this.s.profile(r.user); }
  @Put('online') online(@Req() r: any, @Body() b: any) { return this.s.setOnline(r.user, b?.online); }
  @Put('location') location(@Req() r: any, @Body() b: any) { return this.s.setLocation(r.user, b); }
}
