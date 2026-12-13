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
  Req,
  UnauthorizedException,
} from '@nestjs/common';
import * as bcrypt from 'bcryptjs';
import { OAuth2Client } from 'google-auth-library';
import { Db } from './db';
import { AuthUser, Config, Limiter, Public, Role, signToken } from './security';

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const text = (v: unknown, max: number, name: string, required = true): string | null => {
  if (v == null || v === '') {
    if (required) throw new BadRequestException(`${name} is required.`);
    return null;
  }
  if (typeof v !== 'string' || v.length > max) throw new BadRequestException(`${name} is invalid.`);
  return v.trim();
};
export { text };

@Injectable()
export class AuthService {
  private limiter = new Limiter();
  constructor(
    @Inject('DB') private readonly db: Db,
    @Inject('CONFIG') private readonly config: Config,
  ) {}

  private reply(u: { id: string; role: Role; full_name: string; email: string }) {
    return {
      token: signToken({ id: u.id, role: u.role }, this.config.jwtSecret),
      user: { id: u.id, role: u.role, name: u.full_name, email: u.email },
    };
  }

  private async create(b: any, role: 'customer' | 'driver') {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    const name = text(b.name, 100, 'Name')!;
    const password = text(b.password, 200, 'Password')!;
    if (!EMAIL.test(email)) throw new BadRequestException('Email is invalid.');
    if (password.length < 8) throw new BadRequestException('Password needs at least 8 characters.');
    const phone = text(b.phone, 30, 'Phone', role === 'driver');
    const hash = await bcrypt.hash(password, 10);
    let row: any;
    try {
      row = (
        await this.db.query(
          'INSERT INTO users (email, password_hash, full_name, phone, role) VALUES ($1,$2,$3,$4,$5) RETURNING id, role, full_name, email',
          [email, hash, name, phone, role],
        )
      ).rows[0];
    } catch (e: any) {
      if (/users_email_key|duplicate key/i.test(String(e?.message))) {
        throw new ConflictException('That email is already registered.');
      }
      throw e;
    }
    if (role === 'driver') {
      await this.db.query('INSERT INTO drivers (user_id, vehicle, plate) VALUES ($1,$2,$3)', [
        row.id,
        text(b.vehicle, 60, 'Vehicle', false),
        text(b.plate, 20, 'Plate', false),
      ]);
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

  async login(b: any, ip: string) {
    const email = String(text(b.email, 200, 'Email')).toLowerCase();
    const password = text(b.password, 200, 'Password')!;
    const key = `${ip}|${email}`;
    if (this.limiter.blocked(key)) throw new HttpException('Too many attempts. Try again later.', 429);
    const u = (
      await this.db.query('SELECT id, role, full_name, email, password_hash FROM users WHERE lower(email) = $1', [email])
    ).rows[0];
    const ok = u?.password_hash ? await bcrypt.compare(password, u.password_hash) : false;
    if (!ok) {
      this.limiter.fail(key);
      throw new UnauthorizedException('Wrong email or password.');
    }
    this.limiter.clear(key);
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
    let u = (await this.db.query('SELECT id, role, full_name, email FROM users WHERE google_sub = $1 OR lower(email) = $2', [p.sub, email])).rows[0];
    if (!u) {
      u = (
        await this.db.query(
          "INSERT INTO users (email, google_sub, full_name, role) VALUES ($1,$2,$3,'customer') RETURNING id, role, full_name, email",
          [email, p.sub, String(p.name || email).slice(0, 100)],
        )
      ).rows[0];
    } else {
      await this.db.query('UPDATE users SET google_sub = COALESCE(google_sub, $1) WHERE id = $2', [p.sub, u.id]);
    }
    return this.reply(u);
  }

  async me(user: AuthUser) {
    const u = (await this.db.query('SELECT id, role, full_name, email, phone FROM users WHERE id = $1', [user.id])).rows[0];
    if (!u) throw new UnauthorizedException('Please sign in.');
    return { id: u.id, role: u.role, name: u.full_name, email: u.email, phone: u.phone };
  }
}

@Controller()
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  @Public() @Post('auth/register') register(@Body() b: any) { return this.auth.registerCustomer(b ?? {}); }
  @Public() @Post('auth/register-driver') registerDriver(@Body() b: any) { return this.auth.registerDriver(b ?? {}); }
  @Public() @Post('auth/login') login(@Body() b: any, @Req() req: any) { return this.auth.login(b ?? {}, req.ip ?? ''); }
  @Public() @Post('auth/google') google(@Body() b: any) { return this.auth.google(b ?? {}); }
  @Get('me') me(@Req() req: any) { return this.auth.me(req.user); }
}
