import {
  BadRequestException,
  Body,
  Controller,
  ForbiddenException,
  Get,
  Inject,
  Injectable,
  NotFoundException,
  Param,
  Post,
  Req,
} from '@nestjs/common';
import { text } from './auth';
import { Db } from './db';
import { billableKm, fareFor, haversineKm, isService } from './rates';
import { AuthUser, Public, Roles, UUID } from './security';

const num = (v: unknown, name: string, min: number, max: number): number => {
  if (typeof v !== 'number' || !Number.isFinite(v) || v < min || v > max) {
    throw new BadRequestException(`${name} is invalid.`);
  }
  return v;
};
const point = (p: any, name: string) => ({
  lat: num(p?.lat, `${name} latitude`, -90, 90),
  lng: num(p?.lng, `${name} longitude`, -180, 180),
});

// Which statuses a driver may move a trip to, and from where.
const DRIVER_STEPS: Record<string, string[]> = {
  arrived: ['accepted'],
  ongoing: ['accepted', 'arrived'],
  completed: ['accepted', 'arrived', 'ongoing'],
};

const ACTIVE = ['accepted', 'arrived', 'ongoing'];
const SELECT_JOIN =
  'SELECT b.*, u.full_name AS customer_name FROM bookings b JOIN users u ON u.id = b.customer_id';

@Injectable()
export class BookingsService {
  constructor(@Inject('DB') private readonly db: Db) {}

  /** Price shown before booking. */
  estimate(b: any) {
    if (!isService(b.service)) throw new BadRequestException('Unknown service.');
    const from = point(b.pickup, 'Pickup');
    const to = point(b.drop, 'Destination');
    const km = billableKm(num(b.km, 'Distance', 0, 500), haversineKm(from.lat, from.lng, to.lat, to.lng));
    return { km: Math.round(km * 100) / 100, fare: fareFor(b.service, km) };
  }

  async create(user: AuthUser, b: any) {
    const { km, fare } = this.estimate(b);
    const from = point(b.pickup, 'Pickup');
    const to = point(b.drop, 'Destination');
    const method = b.paymentMethod ?? 'cash';
    if (!['cash', 'gcash', 'maya', 'card'].includes(method)) throw new BadRequestException('Unknown payment method.');
    const open = await this.db.query(
      "SELECT count(*)::int AS n FROM bookings WHERE customer_id = $1 AND status IN ('pending','accepted','arrived','ongoing')",
      [user.id],
    );
    if (open.rows[0].n >= 3) throw new BadRequestException('You already have 3 open bookings.');
    const r = await this.db.query(
      `INSERT INTO bookings (customer_id, service, pickup_label, pickup_lat, pickup_lng,
         drop_label, drop_lat, drop_lng, km, fare, note, payment_method, customer_mobile)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13) RETURNING id`,
      [
        user.id,
        b.service,
        text(b.pickup?.label, 200, 'Pickup name'),
        from.lat,
        from.lng,
        text(b.drop?.label, 200, 'Destination name'),
        to.lat,
        to.lng,
        km,
        fare,
        text(b.note, 500, 'Note', false),
        method,
        text(b.customerMobile, 30, 'Mobile', false),
      ],
    );
    return this.view(r.rows[0].id);
  }

  async list(user: AuthUser) {
    const [col, limit] = user.role === 'customer' ? ['b.customer_id', 100] : user.role === 'driver' ? ['b.driver_id', 100] : [null, 200];
    const r = col
      ? await this.db.query(`${SELECT_JOIN} WHERE ${col} = $1 ORDER BY b.created_at DESC LIMIT ${limit}`, [user.id])
      : await this.db.query(`${SELECT_JOIN} ORDER BY b.created_at DESC LIMIT ${limit}`);
    return r.rows;
  }

  private async view(id: string) {
    return (await this.db.query(`${SELECT_JOIN} WHERE b.id = $1`, [id])).rows[0];
  }

  async get(user: AuthUser, id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const b = await this.view(id);
    if (!b) throw new NotFoundException('Booking not found.');
    const mine = b.customer_id === user.id || b.driver_id === user.id;
    if (!mine && user.role !== 'admin') throw new NotFoundException('Booking not found.');
    return b;
  }

  /** Open jobs for an approved, online driver; nearest to the driver first. */
  async pending(user: AuthUser) {
    const d = (await this.db.query('SELECT status, online, lat, lng FROM drivers WHERE user_id = $1', [user.id])).rows[0];
    if (!d || d.status !== 'approved' || !d.online) return [];
    const r = await this.db.query(
      `SELECT b.*, u.full_name AS customer_name,
         CASE WHEN $1::float8 IS NULL THEN NULL ELSE
           12742 * asin(sqrt(power(sin(radians(b.pickup_lat - $1::float8) / 2), 2)
             + cos(radians($1::float8)) * cos(radians(b.pickup_lat))
             * power(sin(radians(b.pickup_lng - $2::float8) / 2), 2))) END AS away_km
       FROM bookings b JOIN users u ON u.id = b.customer_id WHERE b.status = 'pending'
       ORDER BY away_km ASC NULLS LAST, b.created_at ASC LIMIT 50`,
      [d.lat, d.lng],
    );
    // The customer's number is shared only with the driver who accepts the job.
    return r.rows.map((row: any) => ({ ...row, customer_mobile: null }));
  }

  async accept(user: AuthUser, id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const d = (await this.db.query('SELECT status, online FROM drivers WHERE user_id = $1', [user.id])).rows[0];
    if (!d || d.status !== 'approved') throw new ForbiddenException('Your driver account is not approved yet.');
    if (!d.online) throw new BadRequestException('Go online first.');
    const busy = await this.db.query(
      "SELECT 1 FROM bookings WHERE driver_id = $1 AND status IN ('accepted','arrived','ongoing') LIMIT 1",
      [user.id],
    );
    if (busy.rows.length) throw new BadRequestException('Finish your current trip first.');
    // One statement: only the first driver to ask gets the job.
    const r = await this.db.query(
      "UPDATE bookings SET status = 'accepted', driver_id = $1, updated_at = now() WHERE id = $2 AND status = 'pending' RETURNING id",
      [user.id, id],
    );
    if (!r.rows.length) throw new BadRequestException('This job was already taken or cancelled.');
    return this.view(r.rows[0].id);
  }

  async progress(user: AuthUser, id: string, to: unknown) {
    if (!UUID.test(id)) throw new NotFoundException();
    const from = typeof to === 'string' ? DRIVER_STEPS[to] : undefined;
    if (!from) throw new BadRequestException('Unknown status.');
    const r = await this.db.query(
      `UPDATE bookings SET status = $1, updated_at = now(),
         payment_status = CASE WHEN $1 = 'completed' AND payment_method = 'cash' THEN 'paid' ELSE payment_status END
       WHERE id = $2 AND driver_id = $3 AND status = ANY($4::text[]) RETURNING id`,
      [to, id, user.id, from],
    );
    if (!r.rows.length) throw new BadRequestException('That step is not allowed right now.');
    return this.view(r.rows[0].id);
  }

  async cancel(user: AuthUser, id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    if (user.role === 'driver') {
      // A driver who backs out puts the job back for others.
      const r = await this.db.query(
        "UPDATE bookings SET status = 'pending', driver_id = NULL, updated_at = now() WHERE id = $1 AND driver_id = $2 AND status IN ('accepted','arrived') RETURNING id",
        [id, user.id],
      );
      if (!r.rows.length) throw new BadRequestException('You cannot cancel this trip now.');
      return this.view(r.rows[0].id);
    }
    const r = await this.db.query(
      "UPDATE bookings SET status = 'cancelled', updated_at = now() WHERE id = $1 AND customer_id = $2 AND status IN ('pending','accepted','arrived') RETURNING id",
      [id, user.id],
    );
    if (!r.rows.length) throw new BadRequestException('This booking can no longer be cancelled.');
    return this.view(r.rows[0].id);
  }

  async rate(user: AuthUser, id: string, b: any) {
    if (!UUID.test(id)) throw new NotFoundException();
    const stars = num(b.rating, 'Rating', 1, 5);
    if (!Number.isInteger(stars)) throw new BadRequestException('Rating is invalid.');
    const r = await this.db.query(
      "UPDATE bookings SET rating = $1, rating_comment = $2, updated_at = now() WHERE id = $3 AND customer_id = $4 AND status = 'completed' AND rating IS NULL RETURNING id",
      [stars, text(b.comment, 300, 'Comment', false), id, user.id],
    );
    if (!r.rows.length) throw new BadRequestException('You can rate a finished trip once.');
    return this.view(r.rows[0].id);
  }

  /** The customer sees the driver only while the trip is active. */
  async driverLocation(user: AuthUser, id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const r = await this.db.query(
      `SELECT d.lat, d.lng, d.location_at AS at, b.pickup_lat, b.pickup_lng
       FROM bookings b JOIN drivers d ON d.user_id = b.driver_id
       WHERE b.id = $1 AND b.customer_id = $2 AND b.status = ANY($3::text[])`,
      [id, user.id, ACTIVE],
    );
    if (!r.rows.length) throw new NotFoundException('No driver to show.');
    const x = r.rows[0];
    if (x.lat == null) return { lat: null, lng: null, at: null, etaMinutes: null };
    const km = haversineKm(x.lat, x.lng, x.pickup_lat, x.pickup_lng) * 1.3;
    return { lat: x.lat, lng: x.lng, at: x.at, etaMinutes: Math.max(1, Math.round((km / 25) * 60)) };
  }
}

@Controller()
export class BookingsController {
  constructor(private readonly s: BookingsService) {}

  @Public() @Post('fare/estimate') estimate(@Body() b: any) { return this.s.estimate(b ?? {}); }
  @Roles('customer') @Post('bookings') create(@Req() r: any, @Body() b: any) { return this.s.create(r.user, b ?? {}); }
  @Get('bookings') list(@Req() r: any) { return this.s.list(r.user); }
  @Roles('driver') @Get('bookings/open') open(@Req() r: any) { return this.s.pending(r.user); }
  @Get('bookings/:id') one(@Req() r: any, @Param('id') id: string) { return this.s.get(r.user, id); }
  @Roles('driver') @Post('bookings/:id/accept') accept(@Req() r: any, @Param('id') id: string) { return this.s.accept(r.user, id); }
  @Roles('driver') @Post('bookings/:id/status') step(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.progress(r.user, id, b?.status); }
  @Roles('customer', 'driver') @Post('bookings/:id/cancel') cancel(@Req() r: any, @Param('id') id: string) { return this.s.cancel(r.user, id); }
  @Roles('customer') @Post('bookings/:id/rate') rate(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.rate(r.user, id, b ?? {}); }
  @Roles('customer') @Get('bookings/:id/driver-location') where(@Req() r: any, @Param('id') id: string) { return this.s.driverLocation(r.user, id); }
}
