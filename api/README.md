# GelloRide API (NestJS + PostgreSQL)

The server for the passenger app, rider app and admin web. Plain PostgreSQL, no extensions.

## Run it on your laptop
1. Install Node 20+ and PostgreSQL 15+. Create a database: `createdb gelloride`
2. `cd api && npm install`
3. Copy `.env.example` to `.env`, fill in `DATABASE_URL`, `JWT_SECRET`, `ADMIN_EMAIL`, `ADMIN_PASSWORD`, then load it:
   `set -a; source .env; set +a`
4. `npm run build && npm start` (the tables and first admin are created on start)
5. Open http://localhost:3000/health. It should say `{"ok":true}`.

## Deploy for testing (Supabase database + Render server, both free)
1. **Supabase:** create a project (pick Singapore if offered, and a simple letters-and-numbers database password). Click **Connect** and copy the **Session pooler** connection string (port 5432). Do not use the "Direct connection": it is IPv6 only and fails from Render. Replace `[YOUR-PASSWORD]` in it with your password.
2. **Render:** New > Blueprint > pick this GitHub repo. It reads `render.yaml`, which already has the Supabase host and user. When asked, fill in `PGPASSWORD` (your database password), `ADMIN_EMAIL` and `ADMIN_PASSWORD`. (You can use one `DATABASE_URL` instead, but symbols in the password break it.)
3. Wait for the deploy, then open `https://YOUR-SERVICE.onrender.com/health`. It should say `{"ok":true}`. The tables are created automatically on first start; you do not create them by hand.
4. If you see "max clients reached" errors, switch `DATABASE_URL` to the Supabase **Transaction pooler** (port 6543).

**New tables:** every table you add in a migration must also run `ALTER TABLE ... ENABLE ROW LEVEL SECURITY;`, otherwise Supabase exposes it to the internet through its own API. A test fails if one is missed.

## Demo payment (until PayMongo is ready)
With `DEMO_PAYMENTS=true` (set by `render.yaml`) and no PayMongo key, choosing GCash, Maya or Card opens a fake payment page. Tap **Pay (demo)** and the booking turns **Paid**. No money moves. Remove `DEMO_PAYMENTS` when you add the PayMongo keys.

## Test
`npm test` runs 14 end-to-end checks against a real PostgreSQL engine (PGlite). No database setup needed.

## Main endpoints
| What | Call |
| --- | --- |
| Sign up / in | `POST /auth/register`, `/auth/register-driver`, `/auth/login`, `/auth/google` |
| Price before booking | `POST /fare/estimate` |
| Book, list, cancel, rate | `POST /bookings`, `GET /bookings`, `POST /bookings/:id/cancel`, `/rate` |
| Driver | `PUT /driver/online`, `PUT /driver/location`, `GET /bookings/open`, `POST /bookings/:id/accept`, `/status` |
| Customer sees driver | `GET /bookings/:id/driver-location` |
| Pay | `POST /payments/checkout`, webhook `POST /webhooks/paymongo` |
| Admin | `GET /admin/stats`, `/admin/drivers`, `POST /admin/drivers/:id/approve`, `/admin/bookings?flag=refund` |

## Rules the server enforces (not the phone)
- The fare is calculated on the server from the rates in `src/rates.ts`. The distance sent by the phone cannot be shorter than the straight line.
- Only the first driver to accept gets a job. Drivers must be approved by an admin and online.
- A customer sees only their own bookings, and the driver's position only while the trip is active.
- PayMongo webhooks need a valid signature and the exact amount, otherwise the booking is flagged for review.
- Too many wrong passwords are blocked for 15 minutes.

## Not done yet
The Flutter apps still use Firebase. Moving them onto this API is the next step.
Rates are sample values. The PayMongo request has not been run against PayMongo's servers.
