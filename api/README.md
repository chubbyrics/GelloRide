# GelloRide API (NestJS + PostgreSQL)

The server for the passenger app, rider app and admin web. Plain PostgreSQL, no extensions.

## Run it on your laptop
1. Install Node 20+ and PostgreSQL 15+. Create a database: `createdb gelloride`
2. `cd api && npm install`
3. Copy `.env.example` to `.env`, fill in `DATABASE_URL`, `JWT_SECRET`, `ADMIN_EMAIL`, `ADMIN_PASSWORD`, then load it:
   `set -a; source .env; set +a`
4. `npm run build && npm start` (the tables and first admin are created on start)
5. Open http://localhost:3000/health. It should say `{"ok":true}`.

## Test
`npm test` runs 13 end-to-end checks against a real PostgreSQL engine (PGlite). No database setup needed.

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
