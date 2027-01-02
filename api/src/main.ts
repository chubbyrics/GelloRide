import 'reflect-metadata';
import { NestFactory } from '@nestjs/core';
import { AppModule, configureApp } from './app.module';
import { ChatService } from './chat';
import { poolDb } from './db';
import { migrate, seedAdmin, seedInvites } from './migrate';
import { sealExisting } from './vault';

async function main() {
  // PGHOST (with PGUSER, PGPASSWORD...) wins over DATABASE_URL when both are set.
  const url = process.env.PGHOST ? undefined : process.env.DATABASE_URL;
  const secret = process.env.JWT_SECRET;
  if (!url && !process.env.PGHOST) throw new Error('Set PGHOST, PGUSER and PGPASSWORD (or DATABASE_URL).');
  if (!secret || secret.length < 32) throw new Error('Set JWT_SECRET to a random text of at least 32 characters.');
  const db = poolDb(url);
  await migrate(db);
  await seedAdmin(db, process.env.ADMIN_EMAIL, process.env.ADMIN_PASSWORD);
  await seedInvites(db, process.env.ADMIN_INVITES);
  const app = await NestFactory.create(
    AppModule.register(db, {
      jwtSecret: secret,
      googleClientId: process.env.GOOGLE_CLIENT_ID,
      paymongoSecret: process.env.PAYMONGO_SECRET_KEY,
      paymongoWebhookSecret: process.env.PAYMONGO_WEBHOOK_SECRET,
      demoPayments: process.env.DEMO_PAYMENTS === 'true',
      cashOnly: process.env.CASH_ONLY === 'true',
      minAppVersion: process.env.MIN_APP_VERSION,
      updateUrl: process.env.UPDATE_URL,
      dataKey: process.env.DATA_KEY,
      firebaseAccount: process.env.FIREBASE_SERVICE_ACCOUNT,
      // Render fills RENDER_EXTERNAL_URL with the service's own address.
      publicUrl: (process.env.PUBLIC_URL ?? process.env.RENDER_EXTERNAL_URL ?? 'http://localhost:3000').replace(/\/+$/, ''),
    }),
    { rawBody: true },
  );
  if (process.env.DEMO_PAYMENTS === 'true' && !process.env.PAYMONGO_SECRET_KEY) {
    console.warn('DEMO PAYMENTS ARE ON: bookings can be marked paid with no money. Testing only.');
  }
  configureApp(app);
  // Encrypt anything stored before encryption existed.
  const sealed = await sealExisting(db);
  if (sealed) console.log(`Encrypted ${sealed} stored items.`);
  app.enableCors({ origin: process.env.CORS_ORIGIN?.split(',') ?? false });
  // Clean up chats of finished trips every 10 minutes, as a safety net.
  const chat = app.get(ChatService);
  setInterval(() => chat.purge().catch(() => undefined), 10 * 60 * 1000).unref();
  await app.listen(Number(process.env.PORT ?? 3000), '0.0.0.0');
}
main().catch((e) => {
  console.error(e);
  process.exit(1);
});
