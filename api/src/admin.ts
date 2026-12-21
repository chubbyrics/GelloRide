import { BadRequestException, Controller, Get, Inject, Injectable, NotFoundException, Param, Post, Query } from '@nestjs/common';
import { Db } from './db';
import { Roles, UUID } from './security';

@Injectable()
export class AdminService {
  constructor(@Inject('DB') private readonly db: Db) {}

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
      `SELECT u.id, u.full_name, u.email, u.phone, d.status, d.online, d.vehicle, d.plate, d.color, d.created_at,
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
  @Get('stats') stats() { return this.s.stats(); }
  @Get('drivers') drivers(@Query('status') status?: string) { return this.s.drivers(status); }
  @Post('drivers/:id/approve') approve(@Param('id') id: string) { return this.s.setDriver(id, 'approved'); }
  @Post('drivers/:id/suspend') suspend(@Param('id') id: string) { return this.s.setDriver(id, 'suspended'); }
  @Get('bookings') bookings(@Query('flag') flag?: string) { return this.s.bookings(flag); }
  @Post('bookings/:id/refunded') refunded(@Param('id') id: string) { return this.s.markRefunded(id); }
}
