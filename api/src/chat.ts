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
  Query,
  Req,
} from '@nestjs/common';
import { text } from './auth';
import { Db } from './db';
import { PushService } from './push';
import { Roles, UUID } from './security';

/** Trip chat: only the customer and the driver of an active trip. Deleted when the trip ends. */
@Injectable()
export class ChatService {
  constructor(@Inject('DB') private readonly db: Db, private readonly push: PushService) {}

  private async guard(userId: string, id: string) {
    if (!UUID.test(id)) throw new NotFoundException();
    const b = (await this.db.query('SELECT customer_id, driver_id, status FROM bookings WHERE id = $1', [id])).rows[0] as any;
    if (!b || (b.customer_id !== userId && b.driver_id !== userId)) throw new NotFoundException('Booking not found.');
    if (!['accepted', 'arrived', 'ongoing'].includes(b.status)) {
      throw new ForbiddenException('Chat is only open while a rider is on the trip.');
    }
    return b;
  }

  async list(userId: string, id: string, after: unknown) {
    await this.guard(userId, id);
    const from = Number.isInteger(Number(after)) ? Number(after) : 0;
    const r = await this.db.query(
      'SELECT id, sender_id, body, created_at FROM messages WHERE booking_id = $1 AND id > $2 ORDER BY id LIMIT 200',
      [id, from],
    );
    return r.rows.map((m: any) => ({ id: Number(m.id), mine: m.sender_id === userId, body: m.body, at: m.created_at }));
  }

  async send(userId: string, id: string, b: any) {
    const trip = await this.guard(userId, id);
    const body = text(b?.body, 500, 'Message')!;
    const n = (await this.db.query('SELECT count(*)::int AS n FROM messages WHERE booking_id = $1', [id])).rows[0].n;
    if (n >= 300) throw new BadRequestException('Too many messages in this chat.');
    const r = await this.db.query('INSERT INTO messages (booking_id, sender_id, body) VALUES ($1,$2,$3) RETURNING id, created_at', [id, userId, body]);
    const toRider = userId === trip.customer_id;
    this.push.toUser(toRider ? trip.driver_id : trip.customer_id, 'New message', toRider ? 'Your customer sent you a message.' : 'Your rider sent you a message.');
    return { id: Number(r.rows[0].id), mine: true, body, at: r.rows[0].created_at };
  }

  /** Safety net: chats of finished or cancelled trips never stay around. */
  async purge() {
    await this.db.query("DELETE FROM messages WHERE booking_id IN (SELECT id FROM bookings WHERE status NOT IN ('accepted','arrived','ongoing'))");
  }
}

@Controller()
@Roles('customer', 'driver')
export class ChatController {
  constructor(private readonly s: ChatService) {}
  @Get('bookings/:id/messages') list(@Req() r: any, @Param('id') id: string, @Query('after') after?: string) {
    return this.s.list(r.user.id, id, after);
  }
  @Post('bookings/:id/messages') send(@Req() r: any, @Param('id') id: string, @Body() b: any) {
    return this.s.send(r.user.id, id, b ?? {});
  }
}
