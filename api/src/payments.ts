import {
  BadRequestException,
  Body,
  Controller,
  Headers,
  Inject,
  Injectable,
  Logger,
  NotFoundException,
  Post,
  Req,
  UnauthorizedException,
} from '@nestjs/common';
import { Db } from './db';
import { METHODS, readPaidEvent, verifySignature } from './paymongo';
import { fareFor, isService } from './rates';
import { AuthUser, Config, Public, Roles, UUID } from './security';

const LABEL: Record<string, string> = { sakay: 'Ride', pabili: 'Pabili', padala: 'Padala' };

@Injectable()
export class PaymentsService {
  private log = new Logger('Payments');
  constructor(
    @Inject('DB') private readonly db: Db,
    @Inject('CONFIG') private readonly config: Config,
  ) {}

  /** Starts a PayMongo checkout for one of the customer's open bookings. */
  async checkout(user: AuthUser, b: any) {
    if (!this.config.paymongoSecret) throw new BadRequestException('Online payment is not set up yet.');
    const id = b?.bookingId;
    if (typeof id !== 'string' || !UUID.test(id) || !METHODS[b?.method]) {
      throw new BadRequestException('Unknown booking or payment method.');
    }
    const x = (await this.db.query('SELECT * FROM bookings WHERE id = $1 AND customer_id = $2', [id, user.id])).rows[0];
    if (!x) throw new NotFoundException('Booking not found.');
    if (!['pending', 'accepted', 'arrived'].includes(x.status)) throw new BadRequestException('This booking is closed.');
    if (x.payment_status === 'paid') throw new BadRequestException('Already paid.');
    // Never charge a price the server's own rates do not agree with.
    if (!isService(x.service) || fareFor(x.service, x.km) !== x.fare) throw new BadRequestException('Fare does not match rates.');
    if (x.fare < 20) throw new BadRequestException('Fare is below the minimum.');

    const res = await fetch('https://api.paymongo.com/v1/checkout_sessions', {
      method: 'POST',
      headers: {
        accept: 'application/json',
        'content-type': 'application/json',
        authorization: 'Basic ' + Buffer.from(this.config.paymongoSecret + ':').toString('base64'),
      },
      body: JSON.stringify({
        data: {
          attributes: {
            line_items: [{ name: `GelloRide ${LABEL[x.service]}`, amount: x.fare * 100, currency: 'PHP', quantity: 1 }],
            payment_method_types: METHODS[b.method],
            description: `${x.pickup_label} to ${x.drop_label}`.slice(0, 200),
            reference_number: id,
            metadata: { booking_id: id },
            send_email_receipt: false,
            success_url: `${this.config.publicUrl}/paid.html`,
            cancel_url: `${this.config.publicUrl}/cancelled.html`,
          },
        },
      }),
    });
    const json: any = await res.json().catch(() => ({}));
    if (!res.ok) {
      this.log.error(`PayMongo rejected the checkout (${res.status}) ${JSON.stringify(json)}`);
      throw new BadRequestException('Could not start the payment.');
    }
    await this.db.query(
      "INSERT INTO payments (booking_id, provider, provider_ref, amount, status) VALUES ($1,'paymongo',$2,$3,'created') ON CONFLICT DO NOTHING",
      [id, json.data.id, x.fare],
    );
    return { url: json.data.attributes.checkout_url as string };
  }

  /** PayMongo tells us a payment finished. Signature and amount are both checked. */
  async webhook(raw: string, signature: string | undefined) {
    if (!verifySignature(raw, signature, this.config.paymongoWebhookSecret, Math.floor(Date.now() / 1000))) {
      throw new UnauthorizedException('Bad signature.');
    }
    let body: any;
    try {
      body = JSON.parse(raw);
    } catch {
      throw new BadRequestException('Bad body.');
    }
    const paid = readPaidEvent(body);
    if (!paid || !UUID.test(paid.bookingId)) return { ok: true, ignored: true };
    const x = (await this.db.query('SELECT fare, payment_status FROM bookings WHERE id = $1', [paid.bookingId])).rows[0];
    if (!x) {
      this.log.warn(`Paid event for unknown booking ${paid.bookingId}`);
      return { ok: true, ignored: true };
    }
    const matches = paid.amount === x.fare * 100;
    await this.db.query(
      `INSERT INTO payments (booking_id, provider, provider_ref, amount, status)
       VALUES ($1,'paymongo',$2,$3,$4)
       ON CONFLICT (provider, provider_ref) WHERE provider_ref IS NOT NULL
       DO UPDATE SET status = EXCLUDED.status, amount = EXCLUDED.amount`,
      [paid.bookingId, paid.sessionId, Math.round(paid.amount / 100), matches ? 'paid' : 'review'],
    );
    // Only an unpaid booking changes, so a repeated webhook does nothing new.
    await this.db.query(
      "UPDATE bookings SET payment_status = $1, updated_at = now() WHERE id = $2 AND payment_status IN ('unpaid','review')",
      [matches ? 'paid' : 'review', paid.bookingId],
    );
    return { ok: true };
  }
}

@Controller()
export class PaymentsController {
  constructor(private readonly s: PaymentsService) {}
  @Roles('customer') @Post('payments/checkout') checkout(@Req() r: any, @Body() b: any) { return this.s.checkout(r.user, b ?? {}); }
  @Public() @Post('webhooks/paymongo')
  webhook(@Req() r: any, @Headers('paymongo-signature') sig?: string) {
    return this.s.webhook(r.rawBody ? r.rawBody.toString('utf8') : '', sig);
  }
}
