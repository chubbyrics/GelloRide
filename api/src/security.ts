import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Inject,
  Injectable,
  SetMetadata,
  UnauthorizedException,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import * as jwt from 'jsonwebtoken';
import { Db } from './db';

export interface Config {
  jwtSecret: string;
  googleClientId?: string;
  paymongoSecret?: string;
  paymongoWebhookSecret?: string;
  /** TESTING ONLY: a fake checkout page that marks bookings paid with no money. */
  demoPayments?: boolean;
  /** Where PayMongo sends the customer after paying (a simple web page). */
  publicUrl: string;
  /** Launch setting: only cash bookings are accepted. */
  cashOnly?: boolean;
  /** Oldest app version allowed to run. Older apps are told to update. */
  minAppVersion?: string;
  updateUrl?: string;
  /** Secret for encrypting photos and 2-step secrets (DATA_KEY). */
  dataKey?: string;
  /** Firebase service account JSON for push notifications (FIREBASE_SERVICE_ACCOUNT). Secret. */
  firebaseAccount?: string;
  /** Tests only: replaces the real push sender. */
  pushSend?: (token: string, title: string, body: string) => Promise<void>;
}

export type Role = 'customer' | 'driver' | 'admin';
export interface AuthUser {
  id: string;
  role: Role;
  /** Admins only: super admins can manage people and see logs; staff admins run daily work. */
  level?: 'super' | 'staff';
  /** Admins only: may switch to full (unmasked) contact details. */
  reveal?: boolean;
}

export const Public = () => SetMetadata('public', true);
export const Roles = (...roles: Role[]) => SetMetadata('roles', roles);

export const Super = () => SetMetadata('super', true);

/** Admin sign-ins last 12 hours; everyone else 30 days. */
export const signToken = (u: AuthUser, secret: string) =>
  jwt.sign({ role: u.role, ...(u.level ? { lvl: u.level } : {}) }, secret, { subject: u.id, expiresIn: u.role === 'admin' ? '12h' : '30d' });

/** Remembers for a short time who is blocked or deleted, so each call does not hit the database. */
const status = new Map<string, { ok: boolean; reveal: boolean; changed: number; at: number }>();
export const forgetUser = (id: string) => status.delete(id);

@Injectable()
export class AuthGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    @Inject('CONFIG') private readonly config: Config,
    @Inject('DB') private readonly db: Db,
  ) {}

  private async allowed(id: string): Promise<{ ok: boolean; reveal: boolean; changed: number }> {
    const hit = status.get(id);
    if (hit && Date.now() - hit.at < 15000) return hit;
    const u = (await this.db.query('SELECT blocked, deleted_at, can_reveal, password_changed_at FROM users WHERE id = $1', [id])).rows[0] as any;
    const v = { ok: !!u && !u.blocked && !u.deleted_at, reveal: !!u?.can_reveal, changed: u?.password_changed_at ? Math.floor(new Date(u.password_changed_at).getTime() / 1000) : 0, at: Date.now() };
    status.set(id, v);
    return v;
  }

  async canActivate(ctx: ExecutionContext): Promise<boolean> {
    const targets = [ctx.getHandler(), ctx.getClass()];
    if (this.reflector.getAllAndOverride<boolean>('public', targets)) return true;
    const req = ctx.switchToHttp().getRequest();
    const header: string = req.headers.authorization || '';
    const token = header.startsWith('Bearer ') ? header.slice(7) : '';
    let user: AuthUser;
    let issued = 0;
    try {
      const p = jwt.verify(token, this.config.jwtSecret) as jwt.JwtPayload;
      issued = p.iat ?? 0;
      user = { id: String(p.sub), role: p.role as Role, level: p.role === 'admin' ? (p.lvl === 'staff' ? 'staff' : 'super') : undefined };
    } catch {
      throw new UnauthorizedException('Please sign in.');
    }
    const st = await this.allowed(user.id);
    // A new password signs out every phone that was signed in before it.
    if (!st.ok || issued < st.changed) throw new UnauthorizedException('Please sign in.');
    user.reveal = st.reveal;
    const roles = this.reflector.getAllAndOverride<Role[]>('roles', targets);
    if (roles && !roles.includes(user.role)) throw new ForbiddenException('Not allowed.');
    if (this.reflector.getAllAndOverride<boolean>('super', targets) && user.level !== 'super') {
      throw new ForbiddenException('Only a super admin can do this.');
    }
    req.user = user;
    return true;
  }
}

/** Small in-memory limiter for sign-in attempts. */
export class Limiter {
  private hits = new Map<string, { n: number; reset: number }>();
  constructor(private max = 10, private windowMs = 15 * 60 * 1000) {}
  blocked(key: string): boolean {
    const h = this.hits.get(key);
    return !!h && h.reset > Date.now() && h.n >= this.max;
  }
  fail(key: string) {
    const h = this.hits.get(key);
    if (!h || h.reset <= Date.now()) this.hits.set(key, { n: 1, reset: Date.now() + this.windowMs });
    else h.n++;
  }
  clear(key: string) {
    this.hits.delete(key);
  }
}

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
