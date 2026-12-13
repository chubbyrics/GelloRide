import 'reflect-metadata';
import { NestFactory } from '@nestjs/core';
import { AppModule } from './app.module';
import { poolDb } from './db';
import { migrate, seedAdmin } from './migrate';

async function main() {
  const url = process.env.DATABASE_URL;
  const secret = process.env.JWT_SECRET;
  if (!url) throw new Error('Set DATABASE_URL.');
  if (!secret || secret.length < 32) throw new Error('Set JWT_SECRET to a random text of at least 32 characters.');
  const db = poolDb(url);
  await migrate(db);
  await seedAdmin(db, process.env.ADMIN_EMAIL, process.env.ADMIN_PASSWORD);
  const app = await NestFactory.create(
    AppModule.register(db, {
      jwtSecret: secret,
      googleClientId: process.env.GOOGLE_CLIENT_ID,
      paymongoSecret: process.env.PAYMONGO_SECRET_KEY,
      paymongoWebhookSecret: process.env.PAYMONGO_WEBHOOK_SECRET,
      publicUrl: process.env.PUBLIC_URL ?? 'http://localhost:3000',
    }),
    { rawBody: true },
  );
  app.enableCors({ origin: process.env.CORS_ORIGIN?.split(',') ?? false });
  await app.listen(Number(process.env.PORT ?? 3000), '0.0.0.0');
}
main().catch((e) => {
  console.error(e);
  process.exit(1);
});
