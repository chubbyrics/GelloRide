import {
  BadRequestException,
  Body,
  ConflictException,
  Controller,
  Get,
  HttpException,
  Inject,
  Injectable,
  Post,
  Put,
  Req,
  UnauthorizedException,
} from '@nestjs/common';
import * as bcrypt from 'bcryptjs';
import { OAuth2Client } from 'google-auth-library';
import { Db } from './db';
import { verify as verifyTotp } from './totp';
import { openText } from './vault';
import { AuthUser, Config, forgetUser, Limiter, Public, Role, Roles, signToken } from './security';

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
export const EMAIL_RE = EMAIL;
const text = (v: unknown, max: number, name: string, required = true): string | null => {
  if (v == null || v === '') {
    if (required) throw new BadRequestException(`${name} is required.`);
    return null;
  }
  if (typeof v !== 'string' || v.length > max) throw new BadRequestException(`${name} is invalid.`);
  return v.trim();
};
export { text };

/** Philippine mobile numbers, stored as 09XXXXXXXXX. */
export function phoneOf(v: unknown, required = true): string | null {
  const raw = text(v, 30, 'Mobile number', required);
  if (raw == null) return null;
  let d = raw.replace(/[\s\-()]/g, '');
  if (d.startsWith('+63')) d = '0' + d.slice(3);
  else if (d.startsWith('63') && d.length === 12) d = '0' + d.slice(2);
  if (!/^09\d{9}$/.test(d)) throw new BadRequestException('Enter a mobile number like 09171234567.');
  return d;
}

const plateOf = (v: unknown, required: boolean) => {
  const t = text(v, 12, 'Plate number', required);
  if (t == null) return null;
  const up = t.toUpperCase().replace(/\s+/g, ' ');
  if (!/^[A-Z0-9][A-Z0-9 -]{1,9}$/.test(up)) throw new BadRequestException('Plate number looks wrong.');
  return up;
};
export { plateOf };

/** Bump this when the Terms and Conditions change, so everybody accepts again. */
export const TERMS_VERSION = '2026-12-25';

@Injectable()
export class AuthService {
  private limiter = new Limiter();
  constructor(
    @Inject('DB') private readonly db: Db,
    @Inject('CONFIG') private readonly config: Config,
  ) {}

  private reply(u: { id: string; role: Role; full_name: string; email: string; admin_level?: string; can_reveal?: boolean }) {
    const level = u.role === 'admin' ? (u.admin_level === 'staff' ? 'staff' : 'super') : undefined;
    return {
      token: signToken({ id: u.id, role: u.role, level }, this.config.jwtSecret),
      user: { id: u.id, role: u.role, name: u.full_name, email: u.email, ...(level ? { level, reveal: !!u.can_reveal } : {}) },
    };
  }

  private async create(b: any, role: 'customer' | 'driver') {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    const name = text(b.name, 100, 'Name')!;
    const password = text(b.password, 200, 'Password')!;
    if (!EMAIL.test(email)) throw new BadRequestException('Email is invalid.');
    if (password.length < 8) throw new BadRequestException('Password needs at least 8 characters.');
    if (b.acceptTerms !== true) throw new BadRequestException('Please accept the Terms and Conditions to create an account.');
    const phone = phoneOf(b.phone);
    const plate = role === 'driver' ? plateOf(b.plate, true) : null;
    const vehicle = role === 'driver' ? text(b.vehicle, 60, 'Motorcycle model') : null;
    const color = role === 'driver' ? text(b.color, 30, 'Motorcycle color') : null;
    const hash = await bcrypt.hash(password, 12);
    let row: any;
    try {
      row = (
        await this.db.query(
          'INSERT INTO users (email, password_hash, full_name, phone, role, terms_accepted_at, terms_version) VALUES ($1,$2,$3,$4,$5, now(), $6) RETURNING id, role, full_name, email',
          [email, hash, name, phone, role, TERMS_VERSION],
        )
      ).rows[0];
    } catch (e: any) {
      if (/users_email_key|duplicate key/i.test(String(e?.message))) {
        throw new ConflictException('That email is already registered.');
      }
      throw e;
    }
    if (role === 'driver') {
      await this.db.query('INSERT INTO drivers (user_id, vehicle, plate, color) VALUES ($1,$2,$3,$4)', [row.id, vehicle, plate, color]);
    }
    return this.reply(row);
  }

  registerCustomer(b: any) {
    return this.create(b, 'customer');
  }

  /** Drivers can sign up, but cannot take jobs until an admin approves them. */
  registerDriver(b: any) {
    return this.create(b, 'driver');
  }

  /** First sign-in of an invited admin: they choose their own password. Open for 14 days after the invite. */
  async adminSetup(b: any, ip: string) {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    const key = `setup|${ip}`;
    if (this.limiter.blocked(key)) throw new HttpException('Too many attempts. Try again later.', 429);
    const pw = text(b.password, 200, 'Password')!;
    if (pw.length < 12) throw new BadRequestException('Choose a password of at least 12 characters.');
    const u = (await this.db.query(
      "SELECT id, role, full_name, email, admin_level FROM users WHERE lower(email) = $1 AND role = 'admin' AND password_hash IS NULL AND invited_at > now() - interval '14 days' AND NOT blocked",
      [email],
    )).rows[0] as any;
    if (!u) {
      this.limiter.fail(key);
      throw new BadRequestException('This email is not waiting for a password. Ask the main admin to invite you again.');
    }
    const done = await this.db.query('UPDATE users SET password_hash = $1, invited_at = NULL WHERE id = $2 AND password_hash IS NULL RETURNING id', [await bcrypt.hash(pw, 12), u.id]);
    if (!done.rows.length) throw new BadRequestException('This email is not waiting for a password.');
    return this.reply(u);
  }

  async login(b: any, ip: string) {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    const password = text(b.password, 200, 'Password')!;
    const key = `${ip}|${email}`;
    if (this.limiter.blocked(key)) throw new HttpException('Too many attempts. Try again later.', 429);
    const u = (
      await this.db.query('SELECT id, role, full_name, email, password_hash, blocked, deleted_at, admin_level, can_reveal, totp_secret, totp_enabled FROM users WHERE lower(email) = $1', [email])
    ).rows[0];
    const ok = u?.password_hash ? await bcrypt.compare(password, u.password_hash) : false;
    if (!ok) {
      this.limiter.fail(key);
      throw new UnauthorizedException('Wrong email or password.');
    }
    this.limiter.clear(key);
    if (u.blocked || u.deleted_at) throw new UnauthorizedException('This account is on hold. Please contact GelloRide.');
    if (u.role === 'admin' && u.totp_enabled) {
      if (!b.otp) throw new UnauthorizedException({ message: 'Enter the 6-digit code from your authenticator app.', mfa: true });
      if (!verifyTotp(openText(u.totp_secret), b.otp)) {
        this.limiter.fail(key);
        throw new UnauthorizedException({ message: 'That code is not right. Try the new one.', mfa: true });
      }
    }
    // Optional: the app says which side it is, so a passenger cannot sign in to the rider app.
    if (b.app && b.app !== u.role) throw new UnauthorizedException('This account cannot sign in here.');
    return this.reply(u);
  }

  async google(b: any) {
    if (!this.config.googleClientId) throw new BadRequestException('Google sign-in is not set up yet.');
    const idToken = text(b.idToken, 4000, 'Token')!;
    let p: any;
    try {
      const ticket = await new OAuth2Client(this.config.googleClientId).verifyIdToken({
        idToken,
        audience: this.config.googleClientId,
      });
      p = ticket.getPayload();
    } catch {
      throw new UnauthorizedException('Google sign-in failed.');
    }
    if (!p?.sub || !p.email || !p.email_verified) throw new UnauthorizedException('Google account not verified.');
    const email = String(p.email).toLowerCase();
    let u = (await this.db.query('SELECT id, role, full_name, email, blocked FROM users WHERE google_sub = $1 OR lower(email) = $2', [p.sub, email])).rows[0];
    if (u?.blocked) throw new UnauthorizedException('This account is on hold. Please contact GelloRide.');
    const side = b.app === 'driver' ? 'driver' : 'customer';
    if (u && u.role !== side) throw new UnauthorizedException('This account cannot sign in here.');
    if (!u) {
      u = (
        await this.db.query(
          'INSERT INTO users (email, google_sub, full_name, role) VALUES ($1,$2,$3,$4) RETURNING id, role, full_name, email',
          [email, p.sub, String(p.name || email).slice(0, 100), side],
        )
      ).rows[0];
      // A new rider starts as pending and fills in the motorcycle and documents next.
      if (side === 'driver') await this.db.query('INSERT INTO drivers (user_id) VALUES ($1)', [u.id]);
    } else {
      await this.db.query('UPDATE users SET google_sub = COALESCE(google_sub, $1) WHERE id = $2', [p.sub, u.id]);
    }
    return this.reply(u);
  }

  /** What the person still has to give us before they can use the app. */
  async me(user: AuthUser) {
    const u = (await this.db.query('SELECT id, role, full_name, email, phone, terms_version, blocked, must_change_password FROM users WHERE id = $1', [user.id])).rows[0];
    if (!u || u.blocked) throw new UnauthorizedException('Please sign in.');
    const photos = (await this.db.query('SELECT kind FROM user_photos WHERE user_id = $1', [u.id])).rows.map((r: any) => r.kind);
    const needs: string[] = [];
    let car: any = {};
    if (u.must_change_password) needs.push('password');
    if (u.terms_version !== TERMS_VERSION) needs.push('terms');
    if (!u.phone) needs.push('phone');
    if (!photos.includes('selfie')) needs.push('selfie');
    if (u.role === 'driver') {
      for (const k of ['license', 'orcr', 'valid_id']) if (!photos.includes(k)) needs.push(k);
      const d = (await this.db.query('SELECT plate, vehicle, color FROM drivers WHERE user_id = $1', [u.id])).rows[0];
      if (!d?.plate || !d?.vehicle || !d?.color) needs.push('vehicle');
      car = { plate: d?.plate ?? '', vehicle: d?.vehicle ?? '', color: d?.color ?? '' };
    }
    // Riders and customers get a fresh 30-day sign-in each time they open the app.
    const fresh = u.role === 'admin' ? {} : { token: signToken({ id: u.id, role: u.role }, this.config.jwtSecret) };
    return { ...fresh, id: u.id, role: u.role, name: u.full_name, email: u.email, phone: u.phone, needs, photos, ...car };
  }

  /** "Forgot password?": puts a note on the account for the admin. Same reply whether or not the email exists. */
  async forgot(b: any, ip: string) {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    const key = `forgot|${ip}`;
    if (this.limiter.blocked(key)) throw new HttpException('Too many attempts. Try again later.', 429);
    this.limiter.fail(key);
    await this.db.query("UPDATE users SET reset_requested_at = now() WHERE lower(email) = $1 AND role <> 'admin' AND deleted_at IS NULL", [email]);
    return { ok: true };
  }

  /** Only after signing in with a temporary password. */
  async choosePassword(user: AuthUser, b: any) {
    const pw = text(b.password, 200, 'Password')!;
    if (pw.length < 8) throw new BadRequestException('Password needs at least 8 characters.');
    const r = await this.db.query(
      'UPDATE users SET password_hash = $1, must_change_password = false, password_changed_at = now() WHERE id = $2 AND must_change_password RETURNING id',
      [await bcrypt.hash(pw, 12), user.id],
    );
    if (!r.rows.length) throw new BadRequestException('There is no password change waiting.');
    forgetUser(user.id);
    return this.me(user);
  }

  async setPhone(user: AuthUser, b: any) {
    await this.db.query('UPDATE users SET phone = $1 WHERE id = $2', [phoneOf(b.phone), user.id]);
    return this.me(user);
  }

  /** Plate, motorcycle model and colour, which customers see when a rider accepts. */
  async setVehicle(user: AuthUser, b: any) {
    const r = await this.db.query('UPDATE drivers SET plate = $1, vehicle = $2, color = $3 WHERE user_id = $4 RETURNING user_id', [
      plateOf(b.plate, true),
      text(b.vehicle, 60, 'Motorcycle model'),
      text(b.color, 30, 'Motorcycle color'),
      user.id,
    ]);
    if (!r.rows.length) throw new BadRequestException('Only drivers have a motorcycle.');
    return this.me(user);
  }

  async acceptTerms(user: AuthUser, b: any) {
    if (b.accept !== true) throw new BadRequestException('Please accept the Terms and Conditions.');
    await this.db.query('UPDATE users SET terms_accepted_at = now(), terms_version = $1 WHERE id = $2', [TERMS_VERSION, user.id]);
    return this.me(user);
  }
}

@Controller()
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  @Public() @Post('auth/register') register(@Body() b: any) { return this.auth.registerCustomer(b ?? {}); }
  @Public() @Post('auth/register-driver') registerDriver(@Body() b: any) { return this.auth.registerDriver(b ?? {}); }
  @Public() @Post('auth/login') login(@Body() b: any, @Req() req: any) { return this.auth.login(b ?? {}, req.ip ?? ''); }
  @Public() @Post('auth/admin-setup') adminSetup(@Req() r: any, @Body() b: any) { return this.auth.adminSetup(b ?? {}, r.ip); }
  @Public() @Post('auth/google') google(@Body() b: any) { return this.auth.google(b ?? {}); }
  @Public() @Post('auth/forgot') forgot(@Req() r: any, @Body() b: any) { return this.auth.forgot(b ?? {}, r.ip ?? ''); }
  @Roles('customer', 'driver') @Put('me/password') password(@Req() r: any, @Body() b: any) { return this.auth.choosePassword(r.user, b ?? {}); }
  @Get('me') me(@Req() req: any) { return this.auth.me(req.user); }
  @Put('me/phone') phone(@Req() req: any, @Body() b: any) { return this.auth.setPhone(req.user, b ?? {}); }
  @Roles('driver') @Put('me/vehicle') vehicle(@Req() req: any, @Body() b: any) { return this.auth.setVehicle(req.user, b ?? {}); }
  @Put('me/terms') terms(@Req() req: any, @Body() b: any) { return this.auth.acceptTerms(req.user, b ?? {}); }
}
