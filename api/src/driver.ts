import { BadRequestException, Body, Controller, ForbiddenException, Get, Inject, Injectable, Put, Req } from '@nestjs/common';
import { Db } from './db';
import { AuthUser, Roles } from './security';

@Injectable()
export class DriverService {
  constructor(@Inject('DB') private readonly db: Db) {}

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
    const r = await this.db.query(
      "UPDATE drivers SET lat = $1, lng = $2, location_at = now() WHERE user_id = $3 AND status = 'approved' RETURNING user_id",
      [lat, lng, user.id],
    );
    if (!r.rows.length) throw new ForbiddenException('Your driver account is not approved yet.');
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
  @Get('me') me(@Req() r: any) { return this.s.profile(r.user); }
  @Put('online') online(@Req() r: any, @Body() b: any) { return this.s.setOnline(r.user, b?.online); }
  @Put('location') location(@Req() r: any, @Body() b: any) { return this.s.setLocation(r.user, b); }
}
