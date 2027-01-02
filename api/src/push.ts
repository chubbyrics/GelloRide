import { BadRequestException, Body, Controller, Delete, Inject, Injectable, Post, Req } from '@nestjs/common';
import { JWT } from 'google-auth-library';
import { text } from './auth';
import { Db } from './db';
import { Config, Roles } from './security';

/** Push notifications through Firebase Cloud Messaging. Does nothing until FIREBASE_SERVICE_ACCOUNT is set. */
@Injectable()
export class PushService {
  private readonly send?: (token: string, title: string, body: string) => Promise<void>;

  constructor(@Inject('DB') private readonly db: Db, @Inject('CONFIG') config: Config) {
    this.send = config.pushSend;
    if (this.send || !config.firebaseAccount) return;
    try {
      const a = JSON.parse(config.firebaseAccount);
      if (!a.client_email || !a.private_key || !a.project_id) throw new Error('missing fields');
      const client = new JWT({ email: a.client_email, key: a.private_key, scopes: ['https://www.googleapis.com/auth/firebase.messaging'] });
      this.send = async (token, title, body) => {
        await client.request({
          url: `https://fcm.googleapis.com/v1/projects/${a.project_id}/messages:send`,
          method: 'POST',
          timeout: 10000,
          data: { message: { token, notification: { title, body }, android: { priority: 'HIGH', notification: { channel_id: 'alerts', sound: 'default' } } } },
        });
      };
    } catch {
      console.error('FIREBASE_SERVICE_ACCOUNT is not a valid service account file. Push is off.');
    }
  }

  async register(userId: string, token: unknown) {
    const t = text(token, 512, 'Device token')!;
    await this.db.query(
      'INSERT INTO device_tokens (token, user_id) VALUES ($1,$2) ON CONFLICT (token) DO UPDATE SET user_id = $2, updated_at = now()',
      [t, userId],
    );
    return { ok: true };
  }

  async remove(userId: string, token: unknown) {
    if (typeof token !== 'string') throw new BadRequestException('Device token is required.');
    await this.db.query('DELETE FROM device_tokens WHERE token = $1 AND user_id = $2', [token, userId]);
    return { ok: true };
  }

  /** Never waits and never fails the request that caused it. */
  toUser(userId: string | null | undefined, title: string, body: string) {
    if (!userId) return;
    void this.deliver('SELECT t.token FROM device_tokens t JOIN users u ON u.id = t.user_id WHERE t.user_id = $1 AND NOT u.blocked', [userId], title, body);
  }

  /** A new job: every approved rider who is online and not on a trip. */
  toFreeDrivers(title: string, body: string) {
    void this.deliver(
      `SELECT t.token FROM device_tokens t JOIN drivers d ON d.user_id = t.user_id JOIN users u ON u.id = t.user_id
       WHERE d.online AND d.status = 'approved' AND NOT u.blocked
         AND NOT EXISTS (SELECT 1 FROM bookings b WHERE b.driver_id = d.user_id AND b.status IN ('accepted','arrived','ongoing'))`,
      [], title, body,
    );
  }

  private async deliver(sql: string, params: unknown[], title: string, body: string) {
    if (!this.send) return;
    try {
      const rows = (await this.db.query(sql, params)).rows as any[];
      await Promise.all(rows.map(async ({ token }) => {
        try {
          await this.send!(token, title, body);
        } catch (e: any) {
          // The app was removed from that phone: forget the token.
          if (e?.response?.status === 404) await this.db.query('DELETE FROM device_tokens WHERE token = $1', [token]);
          else console.error('Push failed:', e?.response?.status ?? e?.message);
        }
      }));
    } catch (e: any) {
      console.error('Push failed:', e?.message);
    }
  }
}

@Controller()
@Roles('customer', 'driver')
export class PushController {
  constructor(private readonly s: PushService) {}
  @Post('me/device') register(@Req() r: any, @Body() b: any) { return this.s.register(r.user.id, b?.token); }
  @Delete('me/device') remove(@Req() r: any, @Body() b: any) { return this.s.remove(r.user.id, b?.token); }
}
