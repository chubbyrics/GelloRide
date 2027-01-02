import {
  BadRequestException, Body, CallHandler, ConflictException, Controller, Delete, ExecutionContext, ForbiddenException, Get, Header, HttpException, Inject, Injectable,
  NestInterceptor, NotFoundException, Param, Post, Req, UnauthorizedException,
} from '@nestjs/common';
import * as bcrypt from 'bcryptjs';
import * as crypto from 'node:crypto';
import { map, Observable } from 'rxjs';
import { EMAIL_RE, text } from './auth';
import { Db } from './db';
import { AuthUser, Config, forgetUser, Limiter, Public, Roles, Super, UUID } from './security';
import { newSecret, verify } from './totp';
import { openText, sealText } from './vault';

const ACTIVE = ['pending', 'accepted', 'arrived', 'ongoing'];

@Injectable()
export class SafetyService {
  private publicLimiter = new Limiter(10, 60 * 60 * 1000);
  private errLimiter = new Limiter(60, 60 * 60 * 1000);
  constructor(@Inject('DB') private readonly db: Db, @Inject('CONFIG') private readonly config: Config) {}

  // ---- Account deletion: real removal of personal data -------------------
  /** Removes everything personal. Trip and fare records stay (money records), with the name and contact gone. */
  async erase(id: string) {
    const q = (sql: string) => this.db.query(sql, [id]);
    await q('DELETE FROM user_photos WHERE user_id = $1');
    await q('DELETE FROM messages WHERE sender_id = $1 OR booking_id IN (SELECT id FROM bookings WHERE customer_id = $1 OR driver_id = $1)');
    await q('DELETE FROM trip_points WHERE booking_id IN (SELECT id FROM bookings WHERE customer_id = $1 OR driver_id = $1)');
    await q('DELETE FROM trip_shares WHERE booking_id IN (SELECT id FROM bookings WHERE customer_id = $1 OR driver_id = $1)');
    await q('DELETE FROM sos_events WHERE user_id = $1');
    await q('DELETE FROM issue_reports WHERE user_id = $1');
    await q('DELETE FROM driver_dropouts WHERE driver_id = $1');
    await q('DELETE FROM drivers WHERE user_id = $1');
    await q('DELETE FROM device_tokens WHERE user_id = $1');
    await q("UPDATE bookings SET note = NULL, rating_comment = NULL, customer_mobile = '' WHERE customer_id = $1");
    await this.db.query(
      `UPDATE users SET full_name = 'Deleted user', email = 'deleted-' || id::text || '@deleted.invalid', phone = NULL, password_hash = NULL,
         google_sub = NULL, totp_secret = NULL, totp_enabled = false, blocked = true, deleted_at = now() WHERE id = $1`,
      [id],
    );
    forgetUser(id);
  }

  private async hasActiveTrip(id: string) {
    const r = await this.db.query("SELECT 1 FROM bookings WHERE (customer_id = $1 OR driver_id = $1) AND status IN ('pending','accepted','arrived','ongoing') LIMIT 1", [id]);
    return r.rows.length > 0;
  }

  async deleteMe(user: AuthUser, b: any) {
    if (b.confirm !== 'DELETE') throw new BadRequestException('Type DELETE to confirm.');
    const u = (await this.db.query('SELECT password_hash, role FROM users WHERE id = $1', [user.id])).rows[0] as any;
    if (!u || u.role === 'admin') throw new ForbiddenException('This account cannot be deleted here.');
    if (u.password_hash && !(await bcrypt.compare(String(b.password ?? ''), u.password_hash))) throw new UnauthorizedException('Wrong password.');
    if (await this.hasActiveTrip(user.id)) throw new BadRequestException('Finish or cancel your open trip first.');
    await this.erase(user.id);
    return { deleted: true };
  }

  /** The public web page: email and password. */
  async publicDelete(b: any, ip: string) {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    const key = `${ip}|${email}`;
    if (this.publicLimiter.blocked(key)) throw new HttpException('Too many attempts. Try again later.', 429);
    const u = (await this.db.query('SELECT id, role, password_hash FROM users WHERE lower(email) = $1', [email])).rows[0] as any;
    const ok = u?.password_hash && u.role !== 'admin' ? await bcrypt.compare(String(b.password ?? ''), u.password_hash) : false;
    if (!ok) {
      this.publicLimiter.fail(key);
      throw new UnauthorizedException('Wrong email or password.');
    }
    if (await this.hasActiveTrip(u.id)) throw new BadRequestException('Finish or cancel your open trip first.');
    await this.erase(u.id);
    return { deleted: true };
  }

  /** For people who signed in with Google or forgot the password: the admin removes the account. */
  async deletionRequest(b: any, ip: string) {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    if (!EMAIL_RE.test(email)) throw new BadRequestException('Enter a valid email.');
    if (this.publicLimiter.blocked(ip)) throw new HttpException('Too many requests. Try again later.', 429);
    this.publicLimiter.fail(ip);
    await this.db.query('INSERT INTO deletion_requests (email) VALUES ($1)', [email]);
    return { received: true };
  }

  // ---- SOS ---------------------------------------------------------------
  async sos(user: AuthUser, b: any) {
    const lat = Number(b.lat), lng = Number(b.lng);
    const okPoint = Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180;
    let booking: string | null = null;
    if (b.bookingId) {
      if (!UUID.test(String(b.bookingId))) throw new NotFoundException();
      const r = (await this.db.query('SELECT id FROM bookings WHERE id = $1 AND (customer_id = $2 OR driver_id = $2)', [b.bookingId, user.id])).rows[0] as any;
      booking = r?.id ?? null;
    }
    await this.db.query('INSERT INTO sos_events (user_id, booking_id, lat, lng) VALUES ($1,$2,$3,$4)', [user.id, booking, okPoint ? lat : null, okPoint ? lng : null]);
    return { received: true };
  }

  // ---- Share a trip ------------------------------------------------------
  async share(user: AuthUser, id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const b = (await this.db.query('SELECT status FROM bookings WHERE id = $1 AND (customer_id = $2 OR driver_id = $2)', [id, user.id])).rows[0] as any;
    if (!b) throw new NotFoundException('Booking not found.');
    if (!ACTIVE.includes(b.status)) throw new BadRequestException('This trip is over, so it cannot be shared.');
    const have = (await this.db.query('SELECT token FROM trip_shares WHERE booking_id = $1 AND expires_at > now() ORDER BY created_at DESC LIMIT 1', [id])).rows[0] as any;
    const token = have?.token ?? crypto.randomBytes(18).toString('base64url');
    if (!have) await this.db.query("INSERT INTO trip_shares (token, booking_id, expires_at) VALUES ($1,$2, now() + interval '12 hours')", [token, id]);
    return { url: `${this.config.publicUrl}/t/${token}` };
  }

  /** What the public tracking page may see: first name, motorcycle, route and position, only while the trip is live. */
  async shared(token: string) {
    if (!/^[A-Za-z0-9_-]{10,64}$/.test(token)) throw new NotFoundException();
    const r = (await this.db.query(
      `SELECT b.status, b.pickup_label, b.drop_label, b.drop_lat, b.drop_lng, split_part(dr.full_name, ' ', 1) AS driver_first, d.plate, d.vehicle, d.color,
              d.lat, d.lng, d.location_at
       FROM trip_shares s JOIN bookings b ON b.id = s.booking_id LEFT JOIN users dr ON dr.id = b.driver_id LEFT JOIN drivers d ON d.user_id = b.driver_id
       WHERE s.token = $1 AND s.expires_at > now()`,
      [token],
    )).rows[0] as any;
    if (!r) throw new NotFoundException('This link has expired.');
    const live = ['accepted', 'arrived', 'ongoing'].includes(r.status);
    return {
      status: r.status, live, pickup: r.pickup_label, drop: r.drop_label, dropLat: r.drop_lat, dropLng: r.drop_lng,
      rider: live ? { name: r.driver_first, plate: r.plate, vehicle: r.vehicle, color: r.color, lat: r.lat, lng: r.lng, at: r.location_at } : null,
    };
  }

  // ---- Report an issue -----------------------------------------------------
  async report(user: AuthUser, id: string, b: any) {
    if (!UUID.test(id)) throw new NotFoundException();
    const bk = (await this.db.query('SELECT id FROM bookings WHERE id = $1 AND (customer_id = $2 OR driver_id = $2)', [id, user.id])).rows[0];
    if (!bk) throw new NotFoundException('Booking not found.');
    const kind = String(b.kind ?? 'other');
    if (!['safety', 'fare', 'behavior', 'lost_item', 'app', 'other'].includes(kind)) throw new BadRequestException('Choose what went wrong.');
    const msg = text(b.message, 1000, 'Message', false);
    await this.db.query('INSERT INTO issue_reports (booking_id, user_id, kind, message) VALUES ($1,$2,$3,$4)', [id, user.id, kind, msg]);
    return { received: true };
  }

  // ---- App crash and error reports ---------------------------------------------
  async diagnostics(user: AuthUser | undefined, b: any, ip: string) {
    if (this.errLimiter.blocked(ip)) return { ok: true };
    this.errLimiter.fail(ip);
    const t = (v: unknown, n: number) => (typeof v === 'string' ? v.slice(0, n) : null);
    await this.db.query('INSERT INTO client_errors (user_id, platform, version, message, stack) VALUES ($1,$2,$3,$4,$5)', [user?.id ?? null, t(b.platform, 20), t(b.version, 20), t(b.message, 500), t(b.stack, 4000)]);
    return { ok: true };
  }

  // ---- Admin side ------------------------------------------------------------
  async overview() {
    const rows = async (sql: string) => (await this.db.query(sql)).rows;
    return {
      sos: await rows(`SELECT s.id, s.lat, s.lng, s.created_at, s.booking_id, u.full_name, u.phone, u.role FROM sos_events s LEFT JOIN users u ON u.id = s.user_id WHERE NOT s.handled ORDER BY s.created_at DESC LIMIT 50`),
      reports: await rows(`SELECT r.id, r.kind, r.message, r.created_at, r.booking_id, u.full_name, u.phone, u.role FROM issue_reports r LEFT JOIN users u ON u.id = r.user_id WHERE r.status = 'open' ORDER BY r.created_at DESC LIMIT 100`),
      deletions: await rows(`SELECT id, email, created_at FROM deletion_requests WHERE NOT done ORDER BY created_at LIMIT 100`),
    };
  }
  async resolve(kind: 'sos' | 'report' | 'deletion', id: string) {
    const n = Number(id);
    if (!Number.isInteger(n)) throw new NotFoundException();
    if (kind === 'sos') await this.db.query('UPDATE sos_events SET handled = true WHERE id = $1', [n]);
    else if (kind === 'report') await this.db.query("UPDATE issue_reports SET status = 'resolved' WHERE id = $1", [n]);
    else {
      // Deleting for a person who asked by email: erase the matching account, then close the request.
      const r = (await this.db.query('SELECT email FROM deletion_requests WHERE id = $1', [n])).rows[0] as any;
      if (!r) throw new NotFoundException();
      const u = (await this.db.query("SELECT id FROM users WHERE lower(email) = $1 AND role <> 'admin'", [String(r.email).toLowerCase()])).rows[0] as any;
      if (u) {
        if (await this.hasActiveTrip(u.id)) throw new BadRequestException('This person has an open trip. Try again when it is finished.');
        await this.erase(u.id);
      }
      await this.db.query('UPDATE deletion_requests SET done = true WHERE id = $1', [n]);
    }
    return { id: n };
  }
  async logs() {
    return (await this.db.query(`SELECT l.id, l.action, l.at, u.full_name AS admin FROM admin_logs l LEFT JOIN users u ON u.id = l.admin_id ORDER BY l.id DESC LIMIT 200`)).rows;
  }
  async errors() {
    return (await this.db.query('SELECT id, platform, version, message, at FROM client_errors ORDER BY id DESC LIMIT 100')).rows;
  }
  async createStaff(b: any) {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    if (!EMAIL_RE.test(email)) throw new BadRequestException('Enter a valid email.');
    const pw = text(b.password, 200, 'Password')!;
    if (pw.length < 12) throw new BadRequestException('Admin passwords need at least 12 characters.');
    try {
      const r = (await this.db.query("INSERT INTO users (email, password_hash, full_name, role, admin_level) VALUES ($1,$2,$3,'admin','staff') RETURNING id", [email, await bcrypt.hash(pw, 12), text(b.name, 100, 'Name')])).rows[0] as any;
      return { id: r.id };
    } catch (e: any) {
      if (e?.code === '23505' || /unique|duplicate/i.test(String(e?.message))) throw new ConflictException('That email already has an account.');
      throw e;
    }
  }
  async admins() {
    return (await this.db.query("SELECT id, full_name, email, admin_level, totp_enabled, (password_hash IS NULL) AS waiting, invited_at, can_reveal FROM users WHERE role = 'admin' ORDER BY created_at")).rows;
  }
  async removeAdmin(me: AuthUser, id: string) {
    if (!UUID.test(id) || id === me.id) throw new BadRequestException('You cannot remove yourself.');
    const r = await this.db.query("DELETE FROM users WHERE id = $1 AND role = 'admin' AND admin_level = 'staff' RETURNING id", [id]);
    if (!r.rows.length) throw new BadRequestException('Only staff admins can be removed here.');
    forgetUser(id);
    return { id };
  }
  async mfaSetup(me: AuthUser) {
    const u = (await this.db.query('SELECT email, totp_enabled FROM users WHERE id = $1', [me.id])).rows[0] as any;
    if (u.totp_enabled) throw new BadRequestException('2-step sign-in is already on.');
    const secret = newSecret();
    await this.db.query('UPDATE users SET totp_secret = $1 WHERE id = $2', [sealText(secret), me.id]);
    return { secret, uri: `otpauth://totp/GelloRide:${encodeURIComponent(u.email)}?secret=${secret}&issuer=GelloRide` };
  }
  async mfaEnable(me: AuthUser, b: any) {
    const u = (await this.db.query('SELECT totp_secret FROM users WHERE id = $1', [me.id])).rows[0] as any;
    if (!u?.totp_secret || !verify(openText(u.totp_secret), b.code)) throw new BadRequestException('That code is not right.');
    await this.db.query('UPDATE users SET totp_enabled = true WHERE id = $1', [me.id]);
    return { enabled: true };
  }
  /** Gives a waiting invite 14 more days. */
  async reinvite(id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const r = await this.db.query("UPDATE users SET invited_at = now() WHERE id = $1 AND role = 'admin' AND password_hash IS NULL RETURNING id", [id]);
    if (!r.rows.length) throw new BadRequestException('This admin already has a password.');
    return { id };
  }
  /** Only an admin who can reveal may give or take away that right. */
  async setReveal(me: AuthUser, id: string, allow: boolean) {
    if (!UUID.test(id) || id === me.id) throw new BadRequestException('You cannot change your own access.');
    if (!me.reveal) throw new ForbiddenException('Only the owner can change this.');
    await this.db.query("UPDATE users SET can_reveal = $1 WHERE id = $2 AND role = 'admin'", [allow, id]);
    forgetUser(id);
    return { id };
  }
  async mfaStatus(me: AuthUser) {
    const u = (await this.db.query('SELECT totp_enabled FROM users WHERE id = $1', [me.id])).rows[0] as any;
    return { enabled: !!u?.totp_enabled };
  }
  /** A super admin who lost their phone: another super admin turns it off so they can set it up again. */
  async mfaReset(me: AuthUser, id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    await this.db.query("UPDATE users SET totp_enabled = false, totp_secret = NULL WHERE id = $1 AND role = 'admin'", [id]);
    return { id };
  }
}

@Controller()
export class SafetyController {
  constructor(private readonly s: SafetyService, @Inject('CONFIG') private readonly config: Config) {}

  /** The app asks this when it opens: if its version is older than minVersion it must update. */
  @Public() @Get('public/app-config') appConfig() {
    return {
      minVersion: /^\d+\.\d+\.\d+$/.test(this.config.minAppVersion ?? '') ? this.config.minAppVersion : '0.0.0',
      updateUrl: this.config.updateUrl || 'https://play.google.com/store/apps/details?id=ph.gelloride.gelloride',
    };
  }
  @Roles('customer', 'driver') @Delete('me') deleteMe(@Req() r: any, @Body() b: any) { return this.s.deleteMe(r.user, b ?? {}); }
  @Roles('customer', 'driver') @Post('sos') sos(@Req() r: any, @Body() b: any) { return this.s.sos(r.user, b ?? {}); }
  @Roles('customer', 'driver') @Post('bookings/:id/share') share(@Req() r: any, @Param('id') id: string) { return this.s.share(r.user, id); }
  @Roles('customer', 'driver') @Post('bookings/:id/report') report(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.report(r.user, id, b ?? {}); }
  @Public() @Post('public/delete-account') publicDelete(@Req() r: any, @Body() b: any) { return this.s.publicDelete(b ?? {}, r.ip); }
  @Public() @Post('public/deletion-request') deletionRequest(@Req() r: any, @Body() b: any) { return this.s.deletionRequest(b ?? {}, r.ip); }
  @Public() @Get('public/trip/:token') shared(@Param('token') t: string) { return this.s.shared(t); }
  @Public() @Post('diagnostics') diag(@Req() r: any, @Body() b: any) { return this.s.diagnostics(undefined, b ?? {}, r.ip); }
}

@Controller('admin')
@Roles('admin')
export class AdminSafetyController {
  constructor(private readonly s: SafetyService) {}
  @Get('safety') overview() { return this.s.overview(); }
  @Post('safety/sos/:id/handled') sos(@Param('id') id: string) { return this.s.resolve('sos', id); }
  @Post('safety/reports/:id/resolved') rep(@Param('id') id: string) { return this.s.resolve('report', id); }
  @Super() @Post('safety/deletions/:id/done') del(@Param('id') id: string) { return this.s.resolve('deletion', id); }
  @Super() @Get('logs') logs() { return this.s.logs(); }
  @Super() @Get('errors') errors() { return this.s.errors(); }
  @Super() @Get('admins') admins() { return this.s.admins(); }
  @Super() @Post('admins') createStaff(@Body() b: any) { return this.s.createStaff(b ?? {}); }
  @Super() @Delete('admins/:id') removeAdmin(@Req() r: any, @Param('id') id: string) { return this.s.removeAdmin(r.user, id); }
  @Get('mfa') mfa(@Req() r: any) { return this.s.mfaStatus(r.user); }
  @Post('mfa/setup') setup(@Req() r: any) { return this.s.mfaSetup(r.user); }
  @Post('mfa/enable') enable(@Req() r: any, @Body() b: any) { return this.s.mfaEnable(r.user, b ?? {}); }
  @Super() @Post('admins/:id/reveal') setReveal(@Req() r: any, @Param('id') id: string, @Body() b: any) { return this.s.setReveal(r.user, id, b?.allow === true); }
  @Super() @Post('admins/:id/reinvite') reinvite(@Param('id') id: string) { return this.s.reinvite(id); }
  @Super() @Post('admins/:id/mfa-reset') reset(@Req() r: any, @Param('id') id: string) { return this.s.mfaReset(r.user, id); }
}

const SENSITIVE = new Set(['email', 'phone', 'customer_mobile', 'mobile', 'customerMobile']);
export const maskEmail = (v: string) => {
  const [n, d] = v.split('@');
  return d ? `${n.slice(0, 2)}***@${d}` : '***';
};
export const maskPhone = (v: string) => (v.length > 7 ? `${v.slice(0, 4)}***${v.slice(-4)}` : '***');

function mask(x: any): any {
  if (Array.isArray(x)) return x.map(mask);
  if (x && typeof x === 'object' && !(x instanceof Date) && !Buffer.isBuffer(x)) {
    const o: any = {};
    for (const [k, v] of Object.entries(x)) o[k] = SENSITIVE.has(k) && typeof v === 'string' && v ? (k === 'email' ? maskEmail(v) : maskPhone(v)) : mask(v);
    return o;
  }
  return x;
}

const recent = new Map<string, number>();

/**
 * For admins: hides emails and phone numbers unless the admin may reveal them AND switched
 * "full details" on (the x-reveal header). Also writes down what every admin changed,
 * every time someone opens a document photo, and when full details are used.
 * Contents are never logged, so no passwords end up in the log.
 */
@Injectable()
export class AdminLogInterceptor implements NestInterceptor {
  constructor(@Inject('DB') private readonly db: Db) {}
  private log(adminId: string, action: string) {
    this.db.query('INSERT INTO admin_logs (admin_id, action) VALUES ($1,$2)', [adminId, action]).catch(() => undefined);
  }
  intercept(ctx: ExecutionContext, next: CallHandler): Observable<unknown> {
    const req = ctx.switchToHttp().getRequest();
    const url = String(req.originalUrl ?? req.url).split('?')[0];
    const admin = req.user?.role === 'admin' && url.startsWith('/admin');
    if (!admin) return next.handle();
    const wantsFull = req.headers['x-reveal'] === '1' && req.user.reveal === true;
    const viewsPhoto = req.method === 'GET' && /\/photo\//.test(url);
    return next.handle().pipe(
      map((body) => {
        if (viewsPhoto) { this.log(req.user.id, `VIEW ${url}`); return body; }
        if (req.method !== 'GET') this.log(req.user.id, `${req.method} ${url}`);
        else if (wantsFull) {
          const k = `${req.user.id}|${url}`;
          if (Date.now() - (recent.get(k) ?? 0) > 60000) { recent.set(k, Date.now()); this.log(req.user.id, `FULL DETAILS ${url}`); }
        }
        return wantsFull ? body : mask(body);
      }),
    );
  }
}
