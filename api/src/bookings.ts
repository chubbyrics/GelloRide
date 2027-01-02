import {
  BadRequestException,
  Body,
  Controller,
  ForbiddenException,
  Get, Headers,
  Inject,
  Injectable,
  NotFoundException,
  Param,
  Patch,
  Post,
  Req,
  Res,
} from '@nestjs/common';
import { text } from './auth';
import { Db } from './db';
import { PROMO_MAX, PROMO_PCT, PROMO_TRIPS, billableKm, fareFor, haversineKm, isService, promoActive, promoDiscount, serviceFeeFor } from './rates';
import { sendPhoto } from './photos';
import { AuthUser, Config, Public, Roles, UUID } from './security';
import { PushService } from './push';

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
  ongoing: ['arrived'],
  completed: ['accepted', 'arrived', 'ongoing'],
};

const ACTIVE = ['accepted', 'arrived', 'ongoing'];
// Booking plus the people on it and the last chat message (for the unread dot).
const SELECT_JOIN = `SELECT b.*, u.full_name AS customer_name,
    dr.full_name AS driver_name, d.plate AS driver_plate, d.vehicle AS driver_vehicle, d.color AS driver_color,
    (SELECT round(avg(x.rating)::numeric, 2)::float8 FROM bookings x WHERE x.driver_id = b.driver_id) AS driver_rating,
    (SELECT max(m.id) FROM messages m WHERE m.booking_id = b.id)::int AS last_msg_id,
    (SELECT m.sender_id FROM messages m WHERE m.booking_id = b.id ORDER BY m.id DESC LIMIT 1) AS last_msg_sender
  FROM bookings b JOIN users u ON u.id = b.customer_id
  LEFT JOIN users dr ON dr.id = b.driver_id LEFT JOIN drivers d ON d.user_id = b.driver_id`;

@Injectable()
export class BookingsService {
  constructor(@Inject('DB') private readonly db: Db, @Inject('CONFIG') private readonly config: Config, private readonly push: PushService) {}

  /** Price shown before booking. */
  estimate(b: any) {
    if (!isService(b.service)) throw new BadRequestException('Unknown service.');
    const from = point(b.pickup, 'Pickup');
    const to = point(b.drop, 'Destination');
    const km = billableKm(num(b.km, 'Distance', 0, 500), haversineKm(from.lat, from.lng, to.lat, to.lng));
    const stores = b.service === 'pabili' ? Math.round(num(b.stores ?? 1, 'Number of shops', 1, 10)) : 1;
    return { km: Math.round(km * 100) / 100, fare: fareFor(b.service, km, stores), stores };
  }

  /** True while a passenger has fewer than 3 trips (open or finished) and the pilot promo is running. */
  async promoEligible(userId: string) {
    if (!promoActive()) return false;
    const r = await this.db.query("SELECT count(*)::int AS n FROM bookings WHERE customer_id = $1 AND status <> 'cancelled'", [userId]);
    return r.rows[0].n < PROMO_TRIPS;
  }

  async promo(user: AuthUser) {
    return { eligible: await this.promoEligible(user.id), pct: PROMO_PCT, max: PROMO_MAX };
  }

  async create(user: AuthUser, b: any) {
    const est = this.estimate(b);
    const { km, stores } = est;
    const discount = (await this.promoEligible(user.id)) ? promoDiscount(est.fare) : 0;
    const fare = est.fare - discount;
    const from = point(b.pickup, 'Pickup');
    const to = point(b.drop, 'Destination');
    const method = b.paymentMethod ?? 'cash';
    if (this.config.cashOnly && method !== 'cash') throw new BadRequestException('Cash is the only way to pay for now.');
    // The same request sent twice (bad network, double tap) gives back the same booking.
    const idem = b.idempotencyKey == null ? null : text(b.idempotencyKey, 80, 'Request key');
    if (idem) {
      const dup = (await this.db.query('SELECT id FROM bookings WHERE customer_id = $1 AND idem_key = $2', [user.id, idem])).rows[0] as any;
      if (dup) return this.view(dup.id);
    }
    if (!['cash', 'gcash', 'maya', 'card'].includes(method)) throw new BadRequestException('Unknown payment method.');
    const me = (await this.db.query(
      "SELECT phone, blocked, EXISTS (SELECT 1 FROM user_photos WHERE user_id = $1 AND kind = 'selfie') AS selfie FROM users WHERE id = $1",
      [user.id],
    )).rows[0];
    if (me?.blocked) throw new ForbiddenException('Your account is on hold. Please contact GelloRide.');
    if (!me?.phone || !me.selfie) throw new ForbiddenException('Finish your profile (mobile number and selfie) before booking.');
    const open = await this.db.query(
      "SELECT count(*)::int AS n FROM bookings WHERE customer_id = $1 AND status IN ('pending','accepted','arrived','ongoing')",
      [user.id],
    );
    if (open.rows[0].n >= 3) throw new BadRequestException('You already have 3 open bookings.');
    let r: any;
    try {
      r = await this.db.query(
        `INSERT INTO bookings (customer_id, service, pickup_label, pickup_lat, pickup_lng,
           drop_label, drop_lat, drop_lng, km, fare, note, payment_method, customer_mobile, idem_key, stores, service_fee, discount)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,$17) RETURNING id`,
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
          me.phone,
          idem,
          stores,
          serviceFeeFor(b.service, stores),
          discount,
        ],
      );
    } catch (e: any) {
      if (idem && (e?.code === '23505' || /unique|duplicate/i.test(String(e?.message)))) {
        const dup = (await this.db.query('SELECT id FROM bookings WHERE customer_id = $1 AND idem_key = $2', [user.id, idem])).rows[0] as any;
        if (dup) return this.view(dup.id);
      }
      throw e;
    }
    this.push.toFreeDrivers('New booking!', 'A customer is waiting. Open GelloRide to see it.');
    return this.view(r.rows[0].id);
  }

  async list(user: AuthUser) {
    const [col, limit] = user.role === 'customer' ? ['b.customer_id', 100] : user.role === 'driver' ? ['b.driver_id', 100] : [null, 200];
    const r = col
      ? await this.db.query(`${SELECT_JOIN} WHERE ${col} = $1 ORDER BY b.created_at DESC LIMIT ${limit}`, [user.id])
      : await this.db.query(`${SELECT_JOIN} ORDER BY b.created_at DESC LIMIT ${limit}`);
    return r.rows;
  }

  /** Trip chats are temporary: gone as soon as the trip ends or the rider changes. */
  private async clearChat(id: string) {
    await this.db.query('DELETE FROM messages WHERE booking_id = $1', [id]);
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
    const job = await this.view(r.rows[0].id) as any;
    this.push.toUser(job.customer_id, 'Rider found!', 'A rider accepted your booking.');
    return job;
  }

  async progress(user: AuthUser, id: string, to: unknown) {
    if (!UUID.test(id)) throw new NotFoundException();
    const from = typeof to === 'string' ? DRIVER_STEPS[to] : undefined;
    if (!from) throw new BadRequestException('Unknown status.');
    if (to === 'arrived') {
      // The rider must really be at the pickup (the shop for Pabili): a fresh GPS fix within 200 m.
      // "Start trip" is only possible after this, so it is not checked again.
      const p = (await this.db.query(
        `SELECT b.pickup_lat, b.pickup_lng, d.lat, d.lng, d.location_at FROM bookings b
         JOIN drivers d ON d.user_id = b.driver_id WHERE b.id = $1 AND b.driver_id = $2`,
        [id, user.id],
      )).rows[0];
      if (p) {
        const fresh = p.location_at && Date.now() - new Date(p.location_at).getTime() < 120_000;
        if (!fresh || p.lat == null) {
          throw new BadRequestException('Your location is not updating. Turn on GPS and try again.');
        }
        const away = haversineKm(p.lat, p.lng, p.pickup_lat, p.pickup_lng) * 1000;
        if (away > 200) {
          throw new BadRequestException(`You are about ${Math.round(away)} m from the pickup. Go to the pickup point first.`);
        }
      }
    }
    const r = await this.db.query(
      `UPDATE bookings SET status = $1, updated_at = now(),
         started_at = CASE WHEN $1 = 'ongoing' THEN now() ELSE started_at END,
         payment_status = CASE WHEN $1 = 'completed' AND payment_method = 'cash' THEN 'paid' ELSE payment_status END
       WHERE id = $2 AND driver_id = $3 AND status = ANY($4::text[]) RETURNING id`,
      [to, id, user.id, from],
    );
    if (!r.rows.length) throw new BadRequestException('That step is not allowed right now.');
    if (to === 'completed') await this.clearChat(id);
    const trip = await this.view(r.rows[0].id) as any;
    if (to === 'arrived') this.push.toUser(trip.customer_id, 'Your rider has arrived', trip.service === 'pabili' ? 'Your rider is at the shop.' : 'Your rider is at the pickup.');
    return trip;
  }

  async cancel(user: AuthUser, id: string, reasonIn?: unknown) {
    if (!UUID.test(id)) throw new NotFoundException();
    const reason = text(reasonIn, 200, 'Reason');
    if (!reason) throw new BadRequestException('Reason is required.');
    if (user.role === 'driver') {
      // A driver who backs out puts the job back for others.
      const r = await this.db.query(
        "UPDATE bookings SET status = 'pending', driver_id = NULL, updated_at = now() WHERE id = $1 AND driver_id = $2 AND status IN ('accepted','arrived') RETURNING id",
        [id, user.id],
      );
      if (!r.rows.length) throw new BadRequestException('You cannot cancel this trip now.');
      await this.db.query('INSERT INTO driver_dropouts (driver_id, booking_id, reason) VALUES ($1,$2,$3)', [user.id, id, reason]);
      await this.clearChat(id);
      const again = await this.view(r.rows[0].id) as any;
      this.push.toUser(again.customer_id, 'Finding another rider', 'Your rider gave up the job.');
      this.push.toFreeDrivers('New booking!', 'A customer is waiting. Open GelloRide to see it.');
      return again;
    }
    const r = await this.db.query(
      "UPDATE bookings SET cancelled_after_accept = (driver_id IS NOT NULL), cancelled_by = 'customer', cancel_reason = $3, status = 'cancelled', updated_at = now() WHERE id = $1 AND customer_id = $2 AND status IN ('pending','accepted','arrived') RETURNING id",
      [id, user.id, reason],
    );
    if (!r.rows.length) throw new BadRequestException('This booking can no longer be cancelled.');
    await this.clearChat(id);
    const gone = await this.view(r.rows[0].id) as any;
    this.push.toUser(gone.driver_id, 'Booking cancelled', 'The customer cancelled the job.');
    return gone;
  }

  /**
   * The customer changes a booking. Before a rider accepts, anything can change.
   * After that only the note can change (a new pickup or destination would send the rider elsewhere).
   */
  async edit(user: AuthUser, id: string, b: any) {
    if (!UUID.test(id)) throw new NotFoundException();
    const cur = (await this.db.query('SELECT * FROM bookings WHERE id = $1 AND customer_id = $2', [id, user.id])).rows[0];
    if (!cur) throw new NotFoundException('Booking not found.');
    if (!ACTIVE.concat('pending').includes(cur.status)) throw new BadRequestException('This booking can no longer be changed.');
    const pending = cur.status === 'pending';
    if (!pending && (b.pickup !== undefined || b.drop !== undefined)) {
      throw new BadRequestException('The pickup and destination cannot change after a rider accepts. Cancel and book again instead.');
    }
    let method = cur.payment_method;
    if (b.paymentMethod !== undefined && b.paymentMethod !== cur.payment_method) {
      if (!pending || cur.payment_status !== 'unpaid') throw new BadRequestException('The payment method cannot change now.');
      if (!['cash', 'gcash', 'maya', 'card'].includes(b.paymentMethod)) throw new BadRequestException('Unknown payment method.');
      method = b.paymentMethod;
    }
    const from = b.pickup ? point(b.pickup, 'Pickup') : { lat: cur.pickup_lat, lng: cur.pickup_lng };
    const to = b.drop ? point(b.drop, 'Destination') : { lat: cur.drop_lat, lng: cur.drop_lng };
    let km = cur.km;
    let fare = cur.fare;
    let discount: number = cur.discount ?? 0;
    if (b.pickup || b.drop) {
      km = billableKm(num(b.km, 'Distance', 0, 500), haversineKm(from.lat, from.lng, to.lat, to.lng));
      km = Math.round(km * 100) / 100;
      const gross = fareFor(cur.service, km, cur.stores ?? 1);
      discount = cur.discount > 0 ? promoDiscount(gross) : 0;
      fare = gross - discount;
    }
    if (cur.payment_status !== 'unpaid' && fare !== cur.fare) {
      throw new BadRequestException('This booking is already paid, so the price cannot change. Keep the same distance or cancel it.');
    }
    const note = b.note === undefined ? cur.note : text(b.note, 500, 'Note', false);
    const r = await this.db.query(
      `UPDATE bookings SET pickup_label = $1, pickup_lat = $2, pickup_lng = $3,
         drop_label = $4, drop_lat = $5, drop_lng = $6, km = $7, fare = $8, note = $9,
         payment_method = $10, discount = $14, updated_at = now()
       WHERE id = $11 AND customer_id = $12 AND status = $13 RETURNING id`,
      [
        b.pickup ? text(b.pickup.label, 200, 'Pickup name') : cur.pickup_label,
        from.lat,
        from.lng,
        b.drop ? text(b.drop.label, 200, 'Destination name') : cur.drop_label,
        to.lat,
        to.lng,
        km,
        fare,
        note,
        method,
        id,
        user.id,
        cur.status,
        discount,
      ],
    );
    if (!r.rows.length) throw new BadRequestException('The trip just moved on. Please check it and try again.');
    return this.view(id);
  }

  /** The picture of the other person on an active trip (rider for the customer, customer for the rider). */
  async otherPhoto(user: AuthUser, id: string, who: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    if (who !== 'driver' && who !== 'customer') throw new NotFoundException();
    const b = (await this.db.query('SELECT customer_id, driver_id, status FROM bookings WHERE id = $1', [id])).rows[0];
    const asCustomer = b?.customer_id === user.id;
    const asDriver = b?.driver_id === user.id;
    if (!b || !(asCustomer || asDriver) || !ACTIVE.includes(b.status)) throw new NotFoundException('No photo.');
    // You see the other side only.
    if ((who === 'driver' && !asCustomer) || (who === 'customer' && !asDriver)) throw new NotFoundException('No photo.');
    const owner = who === 'driver' ? b.driver_id : b.customer_id;
    const r = (await this.db.query("SELECT content_type, data FROM user_photos WHERE user_id = $1 AND kind = 'selfie'", [owner])).rows[0];
    if (!r) throw new NotFoundException('No photo.');
    return { type: r.content_type as string, data: Buffer.from(r.data) };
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

  /**
   * The customer sees the driver only while the trip is active.
   * Before pickup the distance and ETA are to the pickup point; once the trip starts, to the destination.
   */
  async driverLocation(user: AuthUser, id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const r = await this.db.query(
      `SELECT d.lat, d.lng, d.location_at AS at, b.status, b.pickup_lat, b.pickup_lng, b.drop_lat, b.drop_lng
       FROM bookings b JOIN drivers d ON d.user_id = b.driver_id
       WHERE b.id = $1 AND b.customer_id = $2 AND b.status = ANY($3::text[])`,
      [id, user.id, ACTIVE],
    );
    if (!r.rows.length) throw new NotFoundException('No driver to show.');
    const x = r.rows[0];
    const phase = x.status === 'ongoing' ? 'dropoff' : 'pickup';
    if (x.lat == null) return { lat: null, lng: null, at: null, phase, etaMinutes: null, distanceKm: null };
    const target = phase === 'dropoff' ? [x.drop_lat, x.drop_lng] : [x.pickup_lat, x.pickup_lng];
    // Roads are longer than a straight line.
    const km = haversineKm(x.lat, x.lng, target[0], target[1]) * 1.3;
    return {
      lat: x.lat,
      lng: x.lng,
      at: x.at,
      phase,
      distanceKm: Math.round(km * 10) / 10,
      etaMinutes: Math.max(1, Math.round((km / 25) * 60)),
    };
  }
}

const older = (a: string, b: string) => {
  const x = a.split('.').map(Number);
  const y = b.split('.').map(Number);
  for (let i = 0; i < 3; i++) if ((x[i] || 0) !== (y[i] || 0)) return (x[i] || 0) < (y[i] || 0);
  return false;
};

/**
 * Old apps work out prices with old rates, so the customer sees one price and the rider another.
 * Once MIN_APP_VERSION is 0.15.0 or newer (the first app that sends its version), old apps cannot book.
 */
export function requireAppVersion(version?: string, min = process.env.MIN_APP_VERSION) {
  if (!min || older(min, '0.15.0')) return;
  if (!version || older(version, min)) {
    throw new BadRequestException('Please update GelloRide from Google Play, then book again.');
  }
}

@Controller()
export class BookingsController {
  constructor(private readonly s: BookingsService) {}

  @Public() @Post('fare/estimate') estimate(@Body() b: any) { return this.s.estimate(b ?? {}); }
  @Roles('customer') @Get('promo') promo(@Req() r: any) { return this.s.promo(r.user); }
  @Roles('customer') @Post('bookings') create(@Req() r: any, @Body() b: any, @Headers('x-app-version') v?: string) {
    requireAppVersion(v);
    return this.s.create(r.user, b ?? {});
  }
  @Get('bookings') list(@Req() r: any) { return this.s.list(r.user); }
  @Roles('driver') @Get('bookings/open') open(@Req() r: any) { return this.s.pending(r.user); }
  @Get('bookings/:id') one(@Req() r: any, @Param('id') id: string) { return this.s.get(r.user, id); }
  @Roles('driver') @Post('bookings/:id/accept') accept(@Req() r: any, @Param('id') id: string) { return this.s.accept(r.user, id); }
  @Roles('driver') @Post('bookings/:id/status') step(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.progress(r.user, id, b?.status); }
  @Roles('customer', 'driver') @Post('bookings/:id/cancel') cancel(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.cancel(r.user, id, b?.reason); }
  @Roles('customer') @Patch('bookings/:id') edit(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.edit(r.user, id, b ?? {}); }
  @Roles('customer', 'driver') @Get('bookings/:id/photo/:who')
  async photo(@Req() r: any, @Param('id') id: string, @Param('who') who: string, @Res({ passthrough: true }) res: any) {
    return sendPhoto(res, await this.s.otherPhoto(r.user, id, who));
  }
  @Roles('customer') @Post('bookings/:id/rate') rate(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.rate(r.user, id, b ?? {}); }
  @Roles('customer') @Get('bookings/:id/driver-location') where(@Req() r: any, @Param('id') id: string) { return this.s.driverLocation(r.user, id); }
}
