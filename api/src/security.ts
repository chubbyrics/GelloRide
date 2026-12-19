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

export interface Config {
  jwtSecret: string;
  googleClientId?: string;
  paymongoSecret?: string;
  paymongoWebhookSecret?: string;
  /** TESTING ONLY: a fake checkout page that marks bookings paid with no money. */
  demoPayments?: boolean;
  /** Where PayMongo sends the customer after paying (a simple web page). */
  publicUrl: string;
}

export type Role = 'customer' | 'driver' | 'admin';
export interface AuthUser {
  id: string;
  role: Role;
}

export const Public = () => SetMetadata('public', true);
export const Roles = (...roles: Role[]) => SetMetadata('roles', roles);

export const signToken = (u: AuthUser, secret: string) =>
  jwt.sign({ role: u.role }, secret, { subject: u.id, expiresIn: '30d' });

@Injectable()
export class AuthGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    @Inject('CONFIG') private readonly config: Config,
  ) {}

  canActivate(ctx: ExecutionContext): boolean {
    const targets = [ctx.getHandler(), ctx.getClass()];
    if (this.reflector.getAllAndOverride<boolean>('public', targets)) return true;
    const req = ctx.switchToHttp().getRequest();
    const header: string = req.headers.authorization || '';
    const token = header.startsWith('Bearer ') ? header.slice(7) : '';
    let user: AuthUser;
    try {
      const p = jwt.verify(token, this.config.jwtSecret) as jwt.JwtPayload;
      user = { id: String(p.sub), role: p.role as Role };
    } catch {
      throw new UnauthorizedException('Please sign in.');
    }
    const roles = this.reflector.getAllAndOverride<Role[]>('roles', targets);
    if (roles && !roles.includes(user.role)) throw new ForbiddenException('Not allowed.');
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
